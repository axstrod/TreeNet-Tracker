import re

import pytest
from starlette.testclient import TestClient

from location_changer.device import PhoneInfo, Problem
from location_changer.engine import Engine
from location_changer.server import Places, Window, create_app


@pytest.fixture
def setup(tmp_path):
    engine = Engine(None, None)
    window = Window()
    quits = []

    async def set_up_app(udid):
        if udid != "good":
            raise Problem("app_missing", "The iPhone app isn't installed yet.")

    app = create_app(engine, Places(tmp_path / "places.json"), window, lambda: quits.append(True), set_up_app)
    client = TestClient(app, base_url="http://127.0.0.1")
    token = re.search(r'name="token" content="([^"]+)"', client.get("/").text).group(1)
    client.headers["X-Token"] = token
    return client, engine, window, quits, token


def test_go_and_restore(setup):
    client, engine, *_ = setup
    assert client.post("/api/go", json={"lat": 37.3, "lon": -121.9}).json()["target"] == [37.3, -121.9]
    assert engine.target == (37.3, -121.9)
    client.post("/api/restore", json={})
    assert engine.target is None


@pytest.mark.parametrize("body", [{}, [], {"lat": 91, "lon": 0}, {"lat": 0, "lon": 181}, {"lat": "nan", "lon": 0}])
def test_bad_spots_are_refused(setup, body):
    client, engine, *_ = setup
    assert client.post("/api/go", json=body).status_code == 400
    assert engine.target is None


def test_other_websites_are_kept_out(setup):
    client, engine, *_ = setup
    assert client.post("/api/go", json={"lat": 1, "lon": 1}, headers={"X-Token": "guess"}).status_code == 403
    assert client.get("/", headers={"Host": "evil.example"}).status_code == 400
    assert engine.target is None


def test_places_are_saved_and_removed(setup):
    client, *_ = setup
    client.post("/api/places/add", json={"lat": 1, "lon": 2, "name": "Café"})
    client.post("/api/places/add", json={"lat": 3, "lon": 4, "name": "Café"})
    client.post("/api/places/add", json={"lat": 5, "lon": 6})
    assert client.get("/api/places").json() == [
        {"name": "5.00000, 6.00000", "lat": 5.0, "lon": 6.0},
        {"name": "Café", "lat": 3.0, "lon": 4.0},
    ]
    assert len(client.post("/api/places/remove", json={"name": "Café"}).json()) == 1


def test_window_close_and_reload(setup):
    client, _, window, quits, token = setup
    client.post("/api/bye", content="guess")
    assert window.closed_at is None
    client.post("/api/bye", content=token)
    assert window.closed_at is not None
    client.get("/api/state")
    assert window.closed_at is None
    client.post("/api/quit", json={})
    assert quits == [True]


def test_setting_up_the_iphone_app(setup):
    client, engine, *_ = setup
    assert client.post("/api/set-up-app", json={}).json() == {"error": "Plug in your iPhone first."}
    engine.phone = PhoneInfo("bad", "iPhone", "26.6")
    assert client.post("/api/set-up-app", json={}).json() == {"error": "The iPhone app isn't installed yet."}
    engine.phone = PhoneInfo("good", "iPhone", "26.6")
    assert client.post("/api/set-up-app", json={}).status_code == 200
