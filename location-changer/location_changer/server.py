"""The local web server behind the window. Listens on 127.0.0.1 only."""

import inspect
import json
import logging
import math
import secrets
import time
from collections.abc import Awaitable, Callable
from pathlib import Path
from typing import Any

from starlette.applications import Starlette
from starlette.middleware import Middleware
from starlette.middleware.trustedhost import TrustedHostMiddleware
from starlette.requests import Request
from starlette.responses import HTMLResponse, JSONResponse, Response
from starlette.routing import Mount, Route
from starlette.staticfiles import StaticFiles

from location_changer.device import explain
from location_changer.engine import Engine

logger = logging.getLogger(__name__)

WEB = Path(__file__).parent / "web"
MAX_PLACES = 100


class Places:
    """Saved spots, kept in a small JSON file."""

    def __init__(self, path: Path) -> None:
        self._path = path

    def load(self) -> list[dict[str, Any]]:
        try:
            places = json.loads(self._path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return []
        return places if isinstance(places, list) else []

    def save(self, places: list[dict[str, Any]]) -> None:
        self._path.parent.mkdir(parents=True, exist_ok=True)
        temporary = self._path.with_suffix(".tmp")
        temporary.write_text(json.dumps(places, ensure_ascii=False, indent=2), encoding="utf-8")
        temporary.replace(self._path)


def parse_spot(body: Any) -> tuple[float, float]:
    try:
        latitude, longitude = float(body["lat"]), float(body["lon"])
    except (KeyError, TypeError, ValueError):
        raise ValueError("A latitude and a longitude are needed.") from None
    if not (math.isfinite(latitude) and math.isfinite(longitude)):
        raise ValueError("A latitude and a longitude are needed.")
    if not (-90 <= latitude <= 90 and -180 <= longitude <= 180):
        raise ValueError("That spot isn't on the map.")
    return latitude, longitude


class Window:
    """Whether a page is open. Used to quit when the window is closed."""

    def __init__(self) -> None:
        self.closed_at: float | None = None

    def seen(self) -> None:
        self.closed_at = None

    def left(self) -> None:
        self.closed_at = time.monotonic()

    def gone_for(self) -> float:
        return 0.0 if self.closed_at is None else time.monotonic() - self.closed_at


def create_app(
    engine: Engine,
    places: Places,
    window: Window,
    quit_app: Callable[[], None],
    set_up_app: Callable[[str], Awaitable[None]],
) -> Starlette:
    # Other websites can send requests to this port but can't read the page, so they never learn the token.
    token = secrets.token_urlsafe(24)

    def guarded(handler: Callable[[Any], Any]) -> Callable[[Request], Any]:
        async def endpoint(request: Request) -> Response:
            if not secrets.compare_digest(request.headers.get("x-token", "").encode(), token.encode()):
                return JSONResponse({"error": "Not allowed."}, 403)
            window.seen()
            try:
                body = await request.json() if request.method == "POST" else None
                answer = handler(body)
                return JSONResponse(await answer if inspect.isawaitable(answer) else answer)
            except ValueError as e:
                return JSONResponse({"error": str(e)}, 400)

        return endpoint

    async def index(_: Request) -> Response:
        page = (WEB / "index.html").read_text(encoding="utf-8").replace("{{TOKEN}}", token)
        return HTMLResponse(page, headers={"Cache-Control": "no-store"})

    async def bye(request: Request) -> Response:
        if secrets.compare_digest(await request.body(), token.encode()):
            window.left()
        return Response(status_code=204)

    def go(body: Any) -> dict[str, Any]:
        engine.go_to(*parse_spot(body))
        return engine.state()

    def restore(_: Any) -> dict[str, Any]:
        engine.restore()
        return engine.state()

    def retry(_: Any) -> dict[str, Any]:
        engine.retry()
        return engine.state()

    def add_place(body: Any) -> list[dict[str, Any]]:
        latitude, longitude = parse_spot(body)
        name = str(body.get("name") or "").strip()[:60] or f"{latitude:.5f}, {longitude:.5f}"
        saved = [p for p in places.load() if p.get("name") != name]
        saved.insert(0, {"name": name, "lat": latitude, "lon": longitude})
        places.save(saved[:MAX_PLACES])
        return places.load()

    def remove_place(body: Any) -> list[dict[str, Any]]:
        if not isinstance(body, dict):
            raise ValueError("A name is needed.")
        places.save([p for p in places.load() if p.get("name") != body.get("name")])
        return places.load()

    async def set_up(_: Any) -> dict[str, Any]:
        if engine.phone is None:
            raise ValueError("Plug in your iPhone first.")
        try:
            await set_up_app(engine.phone.udid)
        except Exception as e:
            logger.exception("setting up the iPhone app failed")
            raise ValueError(explain(e).message) from e
        return {}

    def leave(_: Any) -> dict[str, Any]:
        quit_app()
        return {}

    return Starlette(
        routes=[
            Route("/", index),
            Route("/api/state", guarded(lambda _: engine.state())),
            Route("/api/go", guarded(go), methods=["POST"]),
            Route("/api/restore", guarded(restore), methods=["POST"]),
            Route("/api/retry", guarded(retry), methods=["POST"]),
            Route("/api/places", guarded(lambda _: places.load())),
            Route("/api/places/add", guarded(add_place), methods=["POST"]),
            Route("/api/places/remove", guarded(remove_place), methods=["POST"]),
            Route("/api/set-up-app", guarded(set_up), methods=["POST"]),
            Route("/api/quit", guarded(leave), methods=["POST"]),
            Route("/api/bye", bye, methods=["POST"]),
            Mount("/static", StaticFiles(directory=WEB)),
        ],
        middleware=[Middleware(TrustedHostMiddleware, allowed_hosts=["127.0.0.1"])],
    )
