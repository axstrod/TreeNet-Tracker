import asyncio
import plistlib
from types import SimpleNamespace

import pytest
from pymobiledevice3.exceptions import RemotePairingCompletedError
from pymobiledevice3.pair_records import generate_host_id

from location_changer import pairing
from location_changer.device import Problem


class FakePhone:
    """Stands in for the phone's side of the pairing service."""

    def __init__(self, accepts=True):
        self.accepts = accepts
        self.known = None
        self.pairings = 0


@pytest.fixture
def link(monkeypatch):
    async def close():
        pass

    async def create(phone):
        service = pairing.AppPairing(SimpleNamespace(reader=None, writer=None, close=close), "udid")
        service.phone = phone
        return service

    async def connect(self, autopair=True):
        from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

        record = self.pair_record
        if record is not None and record["private_key"] == self.phone.known:
            return
        self.ed25519_private_key = Ed25519PrivateKey.generate()
        self.phone.pairings += 1
        if self.phone.accepts:
            self.phone.known = self.ed25519_private_key.private_bytes_raw()
        self.save_pair_record()
        raise RemotePairingCompletedError()

    monkeypatch.setattr(pairing.AppPairing, "create", create)
    monkeypatch.setattr(pairing.AppPairing, "connect", connect)


def test_pairs_once_and_then_reuses_the_key(link, tmp_path):
    phone, path = FakePhone(), tmp_path / "new" / "key.plist"
    asyncio.run(pairing._pair(phone, path))
    first = path.read_bytes()
    asyncio.run(pairing._pair(phone, path))
    assert path.read_bytes() == first
    assert phone.pairings == 1
    assert plistlib.loads(first)["identifier"] != generate_host_id()


def test_pairs_again_when_the_phone_forgot(link, tmp_path):
    phone, path = FakePhone(), tmp_path / "key.plist"
    asyncio.run(pairing._pair(phone, path))
    phone.known = None
    asyncio.run(pairing._pair(phone, path))
    assert phone.pairings == 2


def test_gives_up_when_the_phone_never_accepts(link, tmp_path):
    with pytest.raises(Problem) as problem:
        asyncio.run(pairing._pair(FakePhone(accepts=False), tmp_path / "key.plist"))
    assert problem.value.code == "app_pairing"
