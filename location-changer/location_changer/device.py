"""Everything that talks to the iPhone, on top of pymobiledevice3.

`connect()` yields a `Session` once the phone is trusted, in Developer Mode, and has Apple's developer
image mounted. Anything the person has to fix is raised as a `Problem` with plain instructions.
"""

import asyncio
import contextlib
import logging
from collections.abc import AsyncIterator, Callable
from contextlib import asynccontextmanager
from dataclasses import dataclass
from typing import Any

from packaging.version import Version
from pymobiledevice3 import usbmux
from pymobiledevice3.exceptions import (
    AlreadyMountedError,
    ConnectionFailedToUsbmuxdError,
    DeveloperDiskImageNotFoundError,
    DeveloperModeIsNotEnabledError,
    InvalidHostIDError,
    NoDeviceConnectedError,
    NotPairedError,
    NotTrustedError,
    PairingDialogResponsePendingError,
    PairingError,
    PasscodeRequiredError,
    PasswordRequiredError,
    TSSError,
    UserDeniedPairingError,
    UserspaceTunnelUnavailableError,
)
from pymobiledevice3.lockdown import create_using_usbmux
from pymobiledevice3.remote.userspace_tunnel import UserspaceRsdTunnel
from pymobiledevice3.services.amfi import AmfiService
from pymobiledevice3.services.cryptexd import fetch_cryptex_ddi
from pymobiledevice3.services.dvt.instruments.dvt_provider import DvtProvider
from pymobiledevice3.services.dvt.instruments.location_simulation import LocationSimulation
from pymobiledevice3.services.mobile_image_mounter import (
    MobileImageMounterService,
    auto_mount,
    fetch_personalized_ddi,
    image_type_for_device,
    uses_cryptex_image,
)
from pymobiledevice3.services.simulate_location import DtSimulateLocation
from requests.exceptions import RequestException

logger = logging.getLogger(__name__)

TRUST_TIMEOUT = 60
TUNNEL_TIMEOUT = 45
MOUNT_TIMEOUT = 180
COMMAND_TIMEOUT = 15

Progress = Callable[[str], None]


class Problem(Exception):
    """Something the person can fix. `code` picks the help shown in the window."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


@dataclass(frozen=True)
class PhoneInfo:
    udid: str
    name: str
    ios: str


class Session:
    """A live connection that can move the phone. The fake location lasts as long as it stays open."""

    def __init__(self, phone: PhoneInfo, simulation: Any) -> None:
        self.phone = phone
        self._simulation = simulation

    async def set(self, latitude: float, longitude: float) -> None:
        await asyncio.wait_for(self._simulation.set(latitude, longitude), COMMAND_TIMEOUT)

    async def clear(self) -> None:
        await asyncio.wait_for(self._simulation.clear(), COMMAND_TIMEOUT)

    async def alive(self) -> bool:
        return await find_phone(self.phone.udid) is not None


async def find_phone(udid: str | None = None) -> str | None:
    """The UDID of the iPhone plugged in by USB, or None."""
    try:
        devices = await usbmux.list_devices()
    except (ConnectionFailedToUsbmuxdError, ConnectionError) as e:
        raise Problem("driver", "Windows can't talk to iPhones yet.") from e
    for device in devices:
        if device.is_usb and (udid is None or device.matches_udid(udid)):
            return device.serial
    return None


def explain(error: BaseException) -> Problem:
    """Turn a library error into something worth showing."""
    if isinstance(error, Problem):
        return error
    if isinstance(error, (UserDeniedPairingError, InvalidHostIDError)):
        return Problem("trust", "Your iPhone hasn't trusted this PC.")
    if isinstance(
        error,
        (PasswordRequiredError, PasscodeRequiredError),
    ):
        return Problem("locked", "Your iPhone is locked.")
    if isinstance(error, (PairingDialogResponsePendingError, NotTrustedError, NotPairedError, PairingError)):
        return Problem("trust", "Your iPhone hasn't trusted this PC.")
    if isinstance(error, DeveloperModeIsNotEnabledError):
        return Problem("developer_mode", "Developer Mode is off on your iPhone.")
    if isinstance(error, NoDeviceConnectedError):
        return Problem("no_phone", "No iPhone is plugged in.")
    if isinstance(error, (RequestException, TSSError)):
        return Problem("internet", "Couldn't download the files Apple needs for this.")
    if isinstance(error, (DeveloperDiskImageNotFoundError, UserspaceTunnelUnavailableError)):
        return Problem("unsupported", "This iOS version can't be reached from this app.")
    if isinstance(error, (TimeoutError, asyncio.TimeoutError)):
        return Problem("timeout", "Your iPhone stopped answering.")
    detail = str(error) or type(error).__name__
    return Problem("unknown", f"Something went wrong: {detail}")


@asynccontextmanager
async def connect(udid: str, progress: Progress) -> AsyncIterator[Session]:
    progress("Unlock your iPhone and tap Trust if it asks")
    lockdown = await create_using_usbmux(serial=udid, connection_type="USB", pair_timeout=TRUST_TIMEOUT)
    async with contextlib.AsyncExitStack() as stack:
        stack.push_async_callback(lockdown.close)
        phone = PhoneInfo(
            udid=udid,
            name=lockdown.all_values.get("DeviceName") or "iPhone",
            ios=lockdown.product_version,
        )
        logger.info("connected to an iPhone on iOS %s", phone.ios)

        if lockdown.has_developer_mode and not await lockdown.get_developer_mode_status():
            # Puts the switch in Settings, where it is hidden until a developer tool asks for it.
            with contextlib.suppress(Exception):
                await AmfiService(lockdown).reveal_developer_mode_option_in_ui()
            raise Problem("developer_mode", "Developer Mode is off on your iPhone.")

        if Version(phone.ios) >= Version("17.0"):
            progress("Opening a connection to your iPhone")
            tunnel = UserspaceRsdTunnel(serial=udid)
            provider = await asyncio.wait_for(tunnel.aopen(), TUNNEL_TIMEOUT)
            stack.push_async_callback(tunnel.aclose)
            await _mount(provider, progress)
            dvt = await stack.enter_async_context(DvtProvider(provider))
            simulation: Any = await stack.enter_async_context(LocationSimulation(dvt))
        else:
            await _mount(lockdown, progress)
            simulation = DtSimulateLocation(lockdown)
        yield Session(phone, simulation)


async def _mount(provider: Any, progress: Progress) -> None:
    async with MobileImageMounterService(provider) as mounter:
        if await mounter.is_image_mounted(image_type_for_device(provider)):
            return
    progress("Getting your iPhone ready. The first time takes a minute")
    if Version(provider.product_version) >= Version("17.0"):
        # Downloaded off the event loop so the window keeps updating; auto_mount then finds it cached.
        await asyncio.to_thread(fetch_cryptex_ddi if uses_cryptex_image(provider) else fetch_personalized_ddi)
    with contextlib.suppress(AlreadyMountedError):
        await asyncio.wait_for(auto_mount(provider), MOUNT_TIMEOUT)
