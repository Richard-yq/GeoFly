"""GeoFly device helper.

Talks JSON lines with the GeoFly app: commands on stdin, events on stdout.

Commands: {"cmd":"set","lat":25.03,"lon":121.56} | {"cmd":"clear"} | {"cmd":"wifi","enabled":true}
          {"cmd":"select","udid":...} | {"cmd":"forget","udid":...}
Events:   {"event":"device","state":...,"name":...,"ios":...,"link":"usb"|"wifi","message":...}
          {"event":"devices","selected":udid|null,"devices":[{"udid":...,"name":...,"usb":bool}]}
          {"event":"applied","lat":...,"lon":...} | {"event":"cleared"}

When stdin closes (the app quit or crashed) the real location is restored and the helper exits.
One iPhone is used at a time. Once chosen it stays chosen: when it goes away the helper waits for that same
phone, so a simulated location can never land on another one.

USB is preferred. Without a cable, and with Wi-Fi enabled, iPhones that were connected by USB before are
looked for on the local network (Bonjour). `--fake` pretends a device is attached, for UI work without touching a phone.
`--no-usb` ignores the cable, to test Wi-Fi with the phone still plugged in.
"""

import asyncio
import json
import logging
import sys
import tempfile
from pathlib import Path

POLL_SECONDS = 1.5
LIST_SECONDS = 0.5
CALL_TIMEOUT = 10
CONNECT_TIMEOUT = 40
MOUNT_TIMEOUT = 300
WIFI_BROWSE_SECONDS = 4
WIFI_CHECK_SECONDS = 5
LOCKDOWN_PORT = 62078
KNOWN_DEVICES = Path.home() / "Library/Application Support/GeoFly/devices.json"

_out = sys.stdout
sys.stdout = sys.stderr  # stray library prints must never corrupt the protocol


def emit(event, **data):
    _out.write(json.dumps({"event": event, **data}, ensure_ascii=False) + "\n")
    _out.flush()


class NeedsUser(Exception):
    """Something only the user can fix on the phone. `state` tells the app which hint to show."""

    def __init__(self, state, message):
        super().__init__(message)
        self.state = state


class NotOnNetwork(Exception):
    """No known iPhone answered over Wi-Fi. Normal while it is asleep or away."""


class Registry:
    """The iPhones that connected before, and the one the user chose. Kept on disk."""

    def __init__(self, path):
        self.path = path
        self.names = {}  # udid -> name
        self.selected = None
        try:
            saved = json.loads(path.read_text())
            if isinstance(saved, list):  # GeoFly 1.1 kept only a list of UDIDs
                saved = {"names": {u: "iPhone" for u in saved}}
            self.names = {str(u): str(n) for u, n in saved["names"].items()}
            self.selected = saved.get("selected")
        except (OSError, ValueError, KeyError, TypeError, AttributeError):
            pass

    def _save(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.path.write_text(json.dumps({"selected": self.selected, "names": self.names}, ensure_ascii=False))

    def remember(self, udid, name):
        if self.names.get(udid) != name:
            self.names[udid] = name
            self._save()

    def select(self, udid):
        if self.selected != udid:
            self.selected = udid
            self._save()

    def forget(self, udid):
        self.names.pop(udid, None)
        if self.selected == udid:
            self.selected = None
        self._save()

    def candidate(self, usb):
        """The iPhone to use: the chosen one, or the only possible one. None when the user has to choose."""
        if self.selected:
            return self.selected
        pool = usb or list(self.names)
        return pool[0] if len(pool) == 1 else None


class Wanted:
    """What the app asked for. Older locations that were not sent yet are dropped."""

    def __init__(self, registry):
        self.registry = registry
        self.target = None  # None => real location
        self.wifi = True
        self.changed = asyncio.Event()
        self.reselect = asyncio.Event()

    def update(self, target):
        self.target = target
        self.changed.set()

    def select(self, udid):
        if udid != self.registry.selected:
            self.registry.select(udid)
            self._switch()

    def forget(self, udid):
        was_selected = udid == self.registry.selected
        self.registry.forget(udid)
        if was_selected:
            self._switch()

    def _switch(self):
        self.update(None)  # the simulated location belongs to the previous phone
        self.reselect.set()

    async def pause(self, seconds):
        """Sleep, but wake up at once when the user picks another phone."""
        try:
            async with asyncio.timeout(seconds):
                await self.reselect.wait()
        except TimeoutError:
            pass


FAKE_DEVICES = {"FAKE-1": "測試用 iPhone", "FAKE-2": "第二支 iPhone"}


class FakeSession:
    def __init__(self, udid, link, wifi=False):
        self.udid = udid
        self.link = link
        self.info = {"name": FAKE_DEVICES[udid], "ios": "26.0", "link": link}

    async def open(self):
        await asyncio.sleep(0.3)

    async def set(self, lat, lon):
        await asyncio.sleep(0.02)

    async def clear(self):
        await asyncio.sleep(0.02)

    async def alive(self):
        return True

    async def close(self):
        pass


class DeviceSession:
    """Tunnel + DVT channel to one iPhone. The channel must stay open while simulating."""

    def __init__(self, udid, link, wifi=False):
        self.udid = udid
        self.link = link
        self.wifi = wifi  # over USB: also make the phone reachable over Wi-Fi
        self.host = None
        self._checked = 0.0
        self.info = {}
        self._stack = None
        self._location = None

    async def open(self):
        from contextlib import AsyncExitStack

        from pymobiledevice3 import exceptions as ex
        from pymobiledevice3.lockdown import create_using_mobdev2, create_using_usbmux

        self._stack = AsyncExitStack()
        try:
            async with asyncio.timeout(CONNECT_TIMEOUT):
                if self.link == "usb":
                    lockdown = await create_using_usbmux(serial=self.udid, connection_type="USB", pair_timeout=1)
                else:
                    lockdown = await create_using_mobdev2(udid=self.udid, timeout=WIFI_BROWSE_SECONDS)
                    self.host = lockdown.hostname
        except (ex.DeviceNotFoundError, ex.NoDeviceConnectedError):
            raise NotOnNetwork from None
        # Most specific first: these two are subclasses of PairingError.
        except ex.PasswordRequiredError:
            raise NeedsUser("locked", "請先解鎖 iPhone") from None
        except ex.UserDeniedPairingError:
            raise NeedsUser("untrusted", "已拒絕信任，請重新插拔傳輸線後點「信任」") from None
        except (ex.NotPairedError, ex.PairingError):
            raise NeedsUser("untrusted", "請在 iPhone 上點「信任這部電腦」") from None

        self._stack.push_async_callback(lockdown.close)
        self.info = {
            "name": lockdown.all_values.get("DeviceName", "iPhone"),
            "ios": lockdown.product_version,
            "link": self.link,
        }
        major = int(lockdown.product_version.split(".")[0])
        if major < 17:
            raise NeedsUser("unsupported", "GeoFly 需要 iOS 17.4 以上版本")
        if not await lockdown.get_developer_mode_status():
            raise NeedsUser("devmode", "請開啟 設定 › 隱私權與安全性 › 開發者模式")

        if self.link == "usb" and self.wifi and not await lockdown.get_enable_wifi_connections():
            await lockdown.set_enable_wifi_connections(True)

        try:
            async with asyncio.timeout(CONNECT_TIMEOUT):
                await self._open_channel()
        except ex.InvalidServiceError:
            # Developer image is not on the phone yet (first use, or after a reboot).
            from pymobiledevice3.services.mobile_image_mounter import auto_mount

            emit("device", state="preparing", message="首次使用，正在準備開發者映像檔…", **self.info)
            try:
                async with asyncio.timeout(MOUNT_TIMEOUT):
                    await auto_mount(lockdown)
            except ex.AlreadyMountedError:
                pass
            async with asyncio.timeout(CONNECT_TIMEOUT):
                await self._open_channel()

    async def _open_channel(self):
        from contextlib import AsyncExitStack

        from pymobiledevice3.remote.rsd_tunnel import PreferredRsdTunnel
        from pymobiledevice3.remote.userspace_tunnel import UserspaceRsdTunnel
        from pymobiledevice3.services.dvt.instruments.dvt_provider import DvtProvider
        from pymobiledevice3.services.dvt.instruments.location_simulation import LocationSimulation

        async with AsyncExitStack() as attempt:
            if self.link == "usb":
                tunnel = PreferredRsdTunnel(serial=self.udid)
            else:
                tunnel = UserspaceRsdTunnel(provider_factory=self._wifi_provider)
            rsd = await attempt.enter_async_context(tunnel)
            dvt = await attempt.enter_async_context(DvtProvider(rsd))
            self._location = await attempt.enter_async_context(LocationSimulation(dvt))
            self._stack.push_async_exit(attempt.pop_all())

    async def _wifi_provider(self):
        from pymobiledevice3.lockdown import create_using_mobdev2
        from pymobiledevice3.remote.tunnel_service import CoreDeviceTunnelProxy
        from pymobiledevice3.remote.userspace_tunnel import TunnelProvider

        lockdown = await create_using_mobdev2(hostname=self.host, udid=self.udid)
        try:
            return TunnelProvider(await CoreDeviceTunnelProxy.create(lockdown), lockdown)
        except BaseException:
            await lockdown.close()
            raise

    async def alive(self):
        if self.link == "usb":
            return self.udid in await attached_udids()
        now = asyncio.get_running_loop().time()
        if now - self._checked < WIFI_CHECK_SECONDS:
            return True
        for _ in range(3):  # one lost answer is normal on Wi-Fi
            try:
                async with asyncio.timeout(3):
                    _, writer = await asyncio.open_connection(self.host, LOCKDOWN_PORT)
                writer.close()
                self._checked = asyncio.get_running_loop().time()
                return True
            except OSError:  # includes TimeoutError
                await asyncio.sleep(0.5)
        return False

    async def set(self, lat, lon):
        await self._location.set(lat, lon)

    async def clear(self):
        await self._location.clear()

    async def close(self):
        if self._stack is not None:
            stack, self._stack = self._stack, None
            await stack.aclose()


async def attached_udids():
    if "--fake" in sys.argv:
        return list(FAKE_DEVICES)
    if "--no-usb" in sys.argv:
        return []
    from pymobiledevice3.usbmux import list_devices

    return [d.serial for d in await list_devices() if d.is_usb]


async def usb_name(udid):
    """The name of a plugged-in iPhone that never connected before. Does not ask for trust."""
    if udid in FAKE_DEVICES:
        return FAKE_DEVICES[udid]
    from pymobiledevice3.lockdown import create_using_usbmux

    try:
        async with asyncio.timeout(CALL_TIMEOUT):
            lockdown = await create_using_usbmux(serial=udid, connection_type="USB", autopair=False)
            try:
                return lockdown.all_values.get("DeviceName") or "iPhone"
            finally:
                await lockdown.close()
    except Exception:
        logging.warning("could not read the name of a connected iPhone", exc_info=True)
        return "iPhone"


async def watch_devices(registry):
    """Keep the app's device list up to date."""
    last, names = None, {}
    while True:
        try:
            usb = await attached_udids()
            for udid in usb:
                if udid not in registry.names and udid not in names:
                    names[udid] = await usb_name(udid)
            listed = {**{u: names[u] for u in usb if u in names}, **registry.names}
            devices = [{"udid": u, "name": n, "usb": u in usb} for u, n in listed.items()]
            if (registry.selected, devices) != last:
                last = (registry.selected, devices)
                emit("devices", selected=registry.selected, devices=devices)
        except Exception:
            logging.exception("listing devices failed")
        await asyncio.sleep(LIST_SECONDS)


def network_blocked():
    """True when macOS refused the last Bonjour query (Local Network permission is off for GeoFly)."""
    from pymobiledevice3 import bonjour

    # The library sets this once per process; reset it so that every browse is judged on its own.
    blocked, bonjour._warned_multicast_blocked = bonjour._warned_multicast_blocked, False
    return blocked


async def serve_device(session, wanted):
    """Apply wanted locations until the device goes away, a call fails or a better link appears."""
    simulating = False
    try:
        while True:
            try:
                async with asyncio.timeout(POLL_SECONDS):
                    await wanted.changed.wait()
            except TimeoutError:
                if not await session.alive():
                    return
                if session.link == "wifi" and not simulating:
                    # Changing links interrupts a simulation for a moment, so only do it while idle.
                    if not wanted.wifi or session.udid in await attached_udids():
                        return
                continue
            wanted.changed.clear()
            target = wanted.target
            async with asyncio.timeout(CALL_TIMEOUT):
                if target is None:
                    await session.clear()
                    simulating = False
                    emit("cleared")
                else:
                    await session.set(*target)
                    simulating = True
                    emit("applied", lat=target[0], lon=target[1])
            if wanted.reselect.is_set():
                return
    except asyncio.CancelledError:
        if simulating:
            async with asyncio.timeout(3):
                await session.clear()
        raise


async def open_unless_reselected(session, wanted):
    """Open the session. Gives up and returns False when the user picks another phone meanwhile."""
    opening = asyncio.create_task(session.open())
    reselect = asyncio.create_task(wanted.reselect.wait())
    try:
        await asyncio.wait({opening, reselect}, return_when=asyncio.FIRST_COMPLETED)
        if wanted.reselect.is_set():
            return False
        await opening
        return True
    finally:
        reselect.cancel()
        opening.cancel()
        await asyncio.gather(opening, reselect, return_exceptions=True)


async def device_loop(wanted, session_type):
    registry = wanted.registry
    last = None

    def status(state, message="", **info):
        nonlocal last
        if (state, message, info) != last:
            last = (state, message, info)
            emit("device", state=state, message=message, **info)

    while True:
        wanted.reselect.clear()
        session = None
        try:
            usb = await attached_udids()
            udid = registry.candidate(usb)
            name = registry.names.get(udid, "iPhone")
            if udid is None:
                if usb or registry.names:
                    status("choose", "點這裡選擇要使用的 iPhone")
                else:
                    status("none", "第一次請先用傳輸線連接 iPhone")
            elif udid in usb:
                session = session_type(udid, "usb", wifi=wanted.wifi)
                # While waiting for the user (locked, untrusted…) keep that hint instead of flickering.
                if last is None or last[0] in ("none", "network", "choose", "ready"):
                    status("connecting", "正在連線…", name=name)
            elif usb:
                status("choose", "接上的是另一台，點這裡切換", name=name)
                if wanted.wifi:
                    session = session_type(udid, "wifi")
            elif not wanted.wifi:
                status("none", "請接上傳輸線", name=name)
            else:
                session = session_type(udid, "wifi")
                if last is None or last[0] not in ("none", "network"):
                    status("none", "正在 Wi‑Fi 上尋找…", name=name)

            if session is not None and await open_unless_reselected(session, wanted):
                last = None
                registry.remember(udid, session.info["name"])
                registry.select(udid)
                status("ready", **session.info)
                if wanted.target is not None:
                    wanted.changed.set()  # the same phone is back: put the location back
                await serve_device(session, wanted)
        except NeedsUser as e:
            status(e.state, str(e), **session.info)
        except NotOnNetwork:
            if session.link == "wifi" and not usb:
                if network_blocked():
                    status("network", "請允許 GeoFly 使用「區域網路」", name=name)
                else:
                    status("none", "找不到手機，請解鎖或接上傳輸線", name=name)
        except Exception as e:  # any transport failure: report it and try again
            logging.exception("device session failed")
            status("error", f"連線中斷，正在重試（{type(e).__name__}）", **(session.info if session else {}))
        finally:
            if session is not None:
                try:
                    async with asyncio.timeout(5):
                        await session.close()
                except Exception:
                    logging.exception("closing the session failed")
        await wanted.pause(0.3 if last and last[0] == "ready" else POLL_SECONDS)


async def read_commands(wanted):
    reader = asyncio.StreamReader()
    await asyncio.get_running_loop().connect_read_pipe(lambda: asyncio.StreamReaderProtocol(reader), sys.stdin)
    while line := await reader.readline():
        try:
            message = json.loads(line)
            if message["cmd"] == "set":
                lat, lon = float(message["lat"]), float(message["lon"])
                if not (-90 <= lat <= 90 and -180 <= lon <= 180):
                    raise ValueError("coordinate out of range")
                wanted.update((lat, lon))
            elif message["cmd"] == "clear":
                wanted.update(None)
            elif message["cmd"] == "wifi":
                wanted.wifi = bool(message["enabled"])
            elif message["cmd"] == "select":
                wanted.select(str(message["udid"]))
            elif message["cmd"] == "forget":
                wanted.forget(str(message["udid"]))
        except (ValueError, KeyError, TypeError) as e:
            logging.warning("ignored bad command: %s", e)


async def main():
    logging.basicConfig(level=logging.WARNING, stream=sys.stderr)
    fake = "--fake" in sys.argv
    with tempfile.TemporaryDirectory() as scratch:  # a fake run must not touch the real list
        wanted = Wanted(Registry(Path(scratch) / "devices.json" if fake else KNOWN_DEVICES))
        watcher = asyncio.create_task(watch_devices(wanted.registry))
        devices = asyncio.create_task(device_loop(wanted, FakeSession if fake else DeviceSession))
        await read_commands(wanted)
        watcher.cancel()
        devices.cancel()
        await asyncio.wait([devices, watcher], timeout=8)


if __name__ == "__main__":
    asyncio.run(main())
