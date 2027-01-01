import asyncio
from contextlib import asynccontextmanager

from pymobiledevice3.exceptions import UserDeniedPairingError

from location_changer.device import PhoneInfo, Problem, Session
from location_changer.engine import Engine

PIER = (36.9583, -122.0173)
TOWER = (48.8584, 2.2945)


class FakePhone:
    def __init__(self):
        self.plugged_in = True
        self.connect_error = None
        self.connects = 0
        self.calls = []

    async def find(self, udid=None):
        return "UDID" if self.plugged_in else None

    async def set(self, latitude, longitude):
        if not self.plugged_in:
            raise ConnectionError("gone")
        self.calls.append((latitude, longitude))

    async def clear(self):
        self.calls.append("clear")

    @asynccontextmanager
    async def connect(self, udid, progress):
        self.connects += 1
        if self.connect_error:
            raise self.connect_error
        session = Session(PhoneInfo(udid, "Test iPhone", "26.1"), self)
        session.alive = self.is_plugged_in
        yield session

    async def is_plugged_in(self):
        return self.plugged_in


async def until(condition):
    async with asyncio.timeout(2):
        while not condition():
            await asyncio.sleep(0.002)


def scenario(test):
    async def body():
        phone = FakePhone()
        engine = Engine(phone.find, phone.connect, resend_seconds=0.01, retry_seconds=0.01)
        engine.start()
        try:
            await test(phone, engine)
        finally:
            await engine.stop()

    asyncio.run(body())


def test_moves_and_keeps_resending_then_restores():
    async def test(phone, engine):
        await until(lambda: engine.phase == "ready")
        assert phone.calls == []
        engine.go_to(*PIER)
        await until(lambda: phone.calls.count(PIER) >= 3)
        assert engine.phase == "active" and engine.applied == PIER
        engine.go_to(*TOWER)
        await until(lambda: engine.applied == TOWER)
        engine.restore()
        await until(lambda: engine.phase == "ready")
        await asyncio.sleep(0.05)
        assert phone.calls[-1] == "clear" and phone.calls.count("clear") == 1
        assert engine.applied is None

    scenario(test)


def test_goes_back_to_the_spot_after_a_replug():
    async def test(phone, engine):
        engine.go_to(*PIER)
        await until(lambda: engine.phase == "active")
        phone.plugged_in = False
        await until(lambda: engine.phase == "no_phone")
        assert engine.applied is None and engine.target == PIER
        phone.calls.clear()
        phone.plugged_in = True
        await until(lambda: engine.phase == "active")
        assert phone.calls[0] == PIER and phone.connects == 2

    scenario(test)


def test_closing_the_app_restores_the_real_location():
    async def body():
        phone = FakePhone()
        engine = Engine(phone.find, phone.connect, resend_seconds=5, retry_seconds=0.01)
        engine.start()
        engine.go_to(*PIER)
        await until(lambda: engine.phase == "active")
        await engine.stop()
        assert phone.calls == [PIER, "clear"]

    asyncio.run(body())


def test_a_refused_trust_prompt_is_not_repeated_until_asked():
    async def test(phone, engine):
        phone.connect_error = UserDeniedPairingError()
        await until(lambda: engine.phase == "trust")
        seen = phone.connects
        await asyncio.sleep(0.1)
        assert phone.connects == seen
        phone.connect_error = None
        engine.retry()
        await until(lambda: engine.phase == "ready")

    scenario(test)


def test_developer_mode_is_picked_up_without_a_click():
    async def test(phone, engine):
        phone.connect_error = Problem("developer_mode", "Developer Mode is off on your iPhone.")
        await until(lambda: engine.phase == "developer_mode")
        phone.connect_error = None
        await until(lambda: engine.phase == "ready")

    scenario(test)
