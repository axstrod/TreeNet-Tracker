"""Gives the iPhone app the key it needs to work without this PC.

The iPhone app reaches the phone's developer services from the phone itself, and the phone only answers to a
computer it has paired with. So this pairs a second identity over the cable and copies its key into the app.
"""

import contextlib
import logging
import plistlib
from pathlib import Path
from typing import Any

from pymobiledevice3.exceptions import InvalidServiceError, RemotePairingCompletedError
from pymobiledevice3.lockdown import create_using_usbmux
from pymobiledevice3.pair_records import generate_host_id
from pymobiledevice3.remote.tunnel_service import RemotePairingLockdownService
from pymobiledevice3.services.house_arrest import HouseArrestService
from pymobiledevice3.services.installation_proxy import InstallationProxyService

from location_changer.device import Problem

logger = logging.getLogger(__name__)

#: Sideloadly adds to the end of the bundle ID, so only the start is known.
APP_BUNDLE_PREFIX = "com.axstrod.locationchanger"
FILE_NAME = "pairing.plist"


def pairing_file(private_key: bytes, public_key: bytes, identifier: str) -> bytes:
    """The file the iPhone app reads, in the format its `idevice` library defines."""
    return plistlib.dumps({"private_key": private_key, "public_key": public_key, "identifier": identifier})


class AppPairing(RemotePairingLockdownService):
    """Pairs under an identity of its own, stored in `path` instead of with this PC's own pairing."""

    path: Path

    def save_pair_record(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.path.write_bytes(
            pairing_file(
                self.ed25519_private_key.private_bytes_raw(),
                self.ed25519_private_key.public_key().public_bytes_raw(),
                self.identifier,
            )
        )

    @property
    def pair_record(self) -> dict[str, Any] | None:
        try:
            record = plistlib.loads(self.path.read_bytes())
            return {"private_key": record["private_key"], "host_identifier": record["identifier"]}
        except (OSError, KeyError, plistlib.InvalidFileException, ValueError):
            return None


async def _pair(lockdown: Any, path: Path) -> None:
    """Make sure `path` holds a key the phone accepts, making a new one only if it doesn't."""
    for _ in range(2):
        try:
            service = await AppPairing.create(lockdown)
        except InvalidServiceError as e:
            raise Problem("app_unsupported", "This iPhone can't be set up to work without the PC.") from e
        assert isinstance(service, AppPairing)
        service.path = path
        # The phone keeps one key per identifier, so sharing this PC's would undo its own pairing.
        service.identifier = generate_host_id(f"{APP_BUNDLE_PREFIX}.{path.stem}")
        try:
            await service.connect()
        except RemotePairingCompletedError:
            continue  # paired just now; go round again to check the phone accepts it
        finally:
            with contextlib.suppress(Exception):
                await service.close()
        return
    raise Problem("app_pairing", "Your iPhone didn't accept the new pairing.")


async def set_up_app(udid: str, folder: Path) -> None:
    """Pair, then copy the key into the iPhone app's Documents folder."""
    lockdown = await create_using_usbmux(serial=udid, connection_type="USB")
    try:
        async with InstallationProxyService(lockdown) as proxy:
            apps = await proxy.get_apps(application_type="User")
        app = next((name for name in apps if name.startswith(APP_BUNDLE_PREFIX)), None)
        if app is None:
            raise Problem("app_missing", "The iPhone app isn't installed yet. Sideload it, then try again.")
        path = folder / f"iphone-app-{udid}.plist"
        await _pair(lockdown, path)
        async with await HouseArrestService.create(lockdown, app, documents_only=True) as files:
            await files.set_file_contents(f"/Documents/{FILE_NAME}", path.read_bytes())
        logger.info("the iPhone app is set up")
    finally:
        await lockdown.close()
