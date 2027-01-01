"""Starts the server, opens the window, and puts the real location back when the window closes."""

import argparse
import asyncio
import contextlib
import logging
import logging.handlers
import os
import socket
import subprocess
import sys
import time
import urllib.request
import webbrowser
from pathlib import Path

PORT = 47654
#: A reload looks like a close for a moment, so wait this long before quitting.
CLOSE_GRACE_SECONDS = 4.0
#: A browser that exits sooner than this handed the page to one that was already running.
HANDOFF_SECONDS = 5.0

logger = logging.getLogger(__name__)


def data_folder() -> Path:
    base = os.environ.get("LOCALAPPDATA")
    folder = Path(base) / "LocationChanger" if base else Path.home() / ".location-changer"
    folder.mkdir(parents=True, exist_ok=True)
    return folder


def set_up_logging(folder: Path) -> None:
    # The packaged app has no console, and some libraries write to stdout regardless.
    if sys.stdout is None:
        sys.stdout = open(os.devnull, "w", encoding="utf-8")  # noqa: SIM115
    if sys.stderr is None:
        sys.stderr = sys.stdout
    handler = logging.handlers.RotatingFileHandler(
        folder / "log.txt", maxBytes=500_000, backupCount=1, encoding="utf-8"
    )
    logging.basicConfig(
        level=logging.INFO, handlers=[handler], format="%(asctime)s %(levelname)s %(name)s: %(message)s"
    )


def alert(text: str) -> None:
    if sys.platform == "win32":
        import ctypes

        ctypes.windll.user32.MessageBoxW(None, text, "Location Changer", 0x40)
    else:
        print(text)


def find_browser() -> str | None:
    """Edge ships with Windows. Edge and Chrome can both open a page as its own window."""
    for variable in ("PROGRAMFILES(X86)", "PROGRAMFILES", "LOCALAPPDATA"):
        base = os.environ.get(variable)
        for relative in (r"Microsoft\Edge\Application\msedge.exe", r"Google\Chrome\Application\chrome.exe"):
            if base and (path := Path(base) / relative).exists():
                return str(path)
    return None


def open_window(url: str, folder: Path) -> subprocess.Popen[bytes] | None:
    browser = find_browser()
    if browser is None:
        webbrowser.open(url)
        return None
    return subprocess.Popen([
        browser,
        f"--app={url}",
        f"--user-data-dir={folder / 'window'}",
        "--window-size=1120,780",
        "--no-first-run",
        "--no-default-browser-check",
    ])


def already_running(url: str) -> bool:
    try:
        with urllib.request.urlopen(url, timeout=3) as page:
            return b"<title>Location Changer</title>" in page.read()
    except OSError:
        return False


async def run(listener: socket.socket, folder: Path, show_window: bool) -> None:
    import uvicorn

    from location_changer import device, pairing
    from location_changer.engine import Engine
    from location_changer.server import Places, Window, create_app

    engine = Engine(device.find_phone, device.connect)
    window = Window()
    done = asyncio.Event()
    app = create_app(
        engine, Places(folder / "places.json"), window, done.set, lambda udid: pairing.set_up_app(udid, folder)
    )
    server = uvicorn.Server(uvicorn.Config(app, log_config=None, access_log=False, lifespan="off"))
    serving = asyncio.create_task(server.serve(sockets=[listener]))
    engine.start()
    try:
        url = f"http://127.0.0.1:{listener.getsockname()[1]}/"
        browser = open_window(url, folder) if show_window else None
        opened_at = time.monotonic()
        while not done.is_set() and not serving.done() and window.gone_for() < CLOSE_GRACE_SECONDS:
            if browser is not None and browser.poll() is not None:
                if time.monotonic() - opened_at > HANDOFF_SECONDS:
                    break
                browser = None
            with contextlib.suppress(TimeoutError, asyncio.TimeoutError):
                await asyncio.wait_for(done.wait(), 0.5)
    finally:
        await engine.stop()
        server.should_exit = True
        await serving


async def self_test() -> None:
    """Checks that a packaged build has everything, including the network stack used to reach the phone."""
    from pymobiledevice3.remote.userspace_tunnel import UserspaceTun

    from location_changer import device
    from location_changer.server import WEB

    for name in ("index.html", "app.js", "style.css", "vendor/leaflet.js", "vendor/leaflet.css"):
        assert (WEB / name).is_file(), name
    tun = UserspaceTun()
    tun.addr = "fd00::1"
    await tun.up()
    tun.set_peer("fd00::2")
    await tun.close()
    with contextlib.suppress(device.Problem):  # no Apple driver on a build machine
        await device.find_phone()


def main() -> None:
    parser = argparse.ArgumentParser(prog="LocationChanger")
    parser.add_argument("--self-test", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--no-window", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--port", type=int, default=PORT, help=argparse.SUPPRESS)
    options = parser.parse_args()

    folder = data_folder()
    set_up_logging(folder)

    # pymobiledevice3 needs the selector loop on Windows; asyncio's default there breaks its connections.
    loop_factory = asyncio.SelectorEventLoop
    if options.self_test:
        try:
            with asyncio.Runner(loop_factory=loop_factory) as runner:
                runner.run(self_test())
        except BaseException:
            logger.exception("self-test failed")
            sys.exit(1)
        logger.info("self-test passed")
        return

    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        listener.bind(("127.0.0.1", options.port))
    except OSError:
        url = f"http://127.0.0.1:{options.port}/"
        if already_running(url):
            open_window(url, folder)
            return
        alert(f"Another program is using port {options.port}, which Location Changer needs. Close it and try again.")
        sys.exit(1)
    try:
        with asyncio.Runner(loop_factory=loop_factory) as runner:
            runner.run(run(listener, folder, not options.no_window))
    except KeyboardInterrupt:
        pass
    except Exception as e:
        logger.exception("the app stopped")
        alert(f"Location Changer had to close: {e}\n\nDetails are in {folder / 'log.txt'}")
        sys.exit(1)
