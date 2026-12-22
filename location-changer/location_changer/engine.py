"""Keeps one iPhone connected and at the location the person chose."""

import asyncio
import contextlib
import logging
import sys
from collections.abc import Awaitable, Callable
from contextlib import AbstractAsyncContextManager
from typing import Any

from location_changer.device import PhoneInfo, Problem, Progress, Session, explain

logger = logging.getLogger(__name__)

#: How often the chosen spot is sent again. iOS can drift back to real GPS if it is only sent once.
RESEND_SECONDS = 3.0
RETRY_SECONDS = 3.0
#: These need a tap on the phone, so retrying by itself would only nag. A replug or "Try again" retries.
WAIT_FOR_PERSON = {"trust", "unsupported"}

FindPhone = Callable[[], Awaitable[str | None]]
Connect = Callable[[str, Progress], AbstractAsyncContextManager[Session]]


class Engine:
    def __init__(
        self,
        find_phone: FindPhone,
        connect: Connect,
        resend_seconds: float = RESEND_SECONDS,
        retry_seconds: float = RETRY_SECONDS,
    ) -> None:
        self._find_phone = find_phone
        self._connect = connect
        self._resend_seconds = resend_seconds
        self._retry_seconds = retry_seconds
        self._wake = asyncio.Event()
        self._task: asyncio.Task[None] | None = None
        self.phase = "searching"
        self.message = "Looking for your iPhone"
        self.phone: PhoneInfo | None = None
        self.target: tuple[float, float] | None = None
        #: The spot the phone last accepted. It says nothing about which apps believe it.
        self.applied: tuple[float, float] | None = None

    def state(self) -> dict[str, Any]:
        return {
            "phase": self.phase,
            "message": self.message,
            "phone": {"name": self.phone.name, "ios": self.phone.ios} if self.phone else None,
            "target": self.target,
            "applied": self.applied,
        }

    def go_to(self, latitude: float, longitude: float) -> None:
        self.target = (latitude, longitude)
        keep_awake(True)
        self._wake.set()

    def restore(self) -> None:
        self.target = None
        keep_awake(False)
        self._wake.set()

    def retry(self) -> None:
        self._wake.set()

    def start(self) -> None:
        self._task = asyncio.create_task(self._run())

    async def stop(self) -> None:
        """Give the phone its real location back, then disconnect."""
        keep_awake(False)
        if self._task is not None:
            self._task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await self._task
            self._task = None

    async def _run(self) -> None:
        while True:
            udid = None
            try:
                udid = await self._find_phone()
                if udid is None:
                    self._show("no_phone", "Plug your iPhone into this PC with a cable")
                else:
                    self._show("connecting", "Connecting to your iPhone")
                    async with self._connect(udid, lambda text: self._show("connecting", text)) as session:
                        await self._hold(session)
            except asyncio.CancelledError:
                raise
            except Exception as error:
                problem = explain(error)
                if problem.code == "unknown":
                    logger.exception("connection failed")
                else:
                    logger.info("connection problem %s: %r", problem.code, error)
                self._show(problem.code, problem.message)
            finally:
                self.applied = None
                self.phone = None
            if self.phase in WAIT_FOR_PERSON:
                await self._wait_for_person(udid)
            else:
                await self._sleep(self._retry_seconds)

    async def _hold(self, session: Session) -> None:
        self.phone = session.phone
        try:
            while True:
                self._wake.clear()
                target = self.target
                if target is not None:
                    await session.set(*target)
                    self.applied = target
                    self._show("active", "Fake location is on")
                else:
                    if self.applied is not None:
                        await session.clear()
                        self.applied = None
                    self._show("ready", "Connected")
                await self._sleep(self._resend_seconds)
                if not await session.alive():
                    raise Problem("no_phone", "Your iPhone was unplugged")
        except asyncio.CancelledError:
            if self.applied is not None:
                with contextlib.suppress(Exception):
                    await session.clear()
                    await asyncio.sleep(0.3)  # clear has no reply; let it leave before the link closes
            raise

    async def _wait_for_person(self, udid: str | None) -> None:
        while not await self._sleep(self._retry_seconds):
            with contextlib.suppress(Exception):
                if await self._find_phone() != udid:
                    return

    async def _sleep(self, seconds: float) -> bool:
        """Sleep, or return True early when the person did something."""
        try:
            await asyncio.wait_for(self._wake.wait(), seconds)
        except (TimeoutError, asyncio.TimeoutError):
            return False
        self._wake.clear()
        return True

    def _show(self, phase: str, message: str) -> None:
        self.phase, self.message = phase, message


def keep_awake(on: bool) -> None:
    """Stop Windows going to sleep while a location is held, since sleeping drops the connection."""
    if sys.platform != "win32":
        return
    import ctypes

    es_continuous, es_system_required = 0x80000000, 0x00000001
    ctypes.windll.kernel32.SetThreadExecutionState(es_continuous | (es_system_required if on else 0))
