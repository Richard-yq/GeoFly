"""python -m unittest backend/test_geofly_helper.py — no phone needed."""

import asyncio
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import geofly_helper as h

A, B = "PHONE-A", "PHONE-B"


class World:
    """Which phones are reachable, and every call made to each."""

    def __init__(self):
        self.usb, self.wifi, self.calls = [], [], []

    def session_type(world):
        class Session:
            def __init__(self, udid, link, wifi=False):
                self.udid, self.link = udid, link
                self.info = {"name": udid.title(), "ios": "26", "link": link}

            def reachable(self):
                return self.udid in (world.usb if self.link == "usb" else world.wifi)

            async def open(self):
                if not self.reachable():
                    raise h.NotOnNetwork
                world.calls.append((self.udid, "open", self.link))

            async def set(self, lat, lon):
                world.calls.append((self.udid, "set", lat))

            async def clear(self):
                world.calls.append((self.udid, "clear"))

            async def alive(self):
                return self.reachable()

            async def close(self):
                pass

        return Session

    def of(self, udid, kind):
        return [c for c in self.calls if c[:2] == (udid, kind)]


class HelperTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.world, self.events = World(), []
        self.saved = (h.POLL_SECONDS, h.emit, h.attached_udids, h.network_blocked)
        h.POLL_SECONDS = 0.02
        h.emit = lambda event, **data: self.events.append({"event": event, **data})
        h.network_blocked = lambda: False

        async def attached():
            return list(self.world.usb)

        h.attached_udids = attached
        self.dir = tempfile.TemporaryDirectory()
        self.path = Path(self.dir.name) / "devices.json"

    async def asyncTearDown(self):
        self.task.cancel()
        await asyncio.gather(self.task, return_exceptions=True)
        h.POLL_SECONDS, h.emit, h.attached_udids, h.network_blocked = self.saved
        self.dir.cleanup()

    def start(self, saved=None):
        if saved is not None:
            self.path.write_text(json.dumps(saved))
        self.registry = h.Registry(self.path)
        self.wanted = h.Wanted(self.registry)
        self.task = asyncio.create_task(h.device_loop(self.wanted, self.world.session_type()))

    async def settle(self):
        await asyncio.sleep(0.45)

    def state(self):
        return [e for e in self.events if e["event"] == "device"][-1]["state"]

    async def test_single_phone_is_used_and_remembered(self):
        self.world.usb = [A]
        self.start()
        await self.settle()
        self.assertEqual(self.state(), "ready")
        self.assertEqual(h.Registry(self.path).selected, A)

    async def test_two_phones_wait_for_a_choice(self):
        self.world.usb = [A, B]
        self.start()
        await self.settle()
        self.assertEqual((self.state(), self.world.calls), ("choose", []))
        self.wanted.select(B)
        await self.settle()
        self.assertEqual(self.world.of(B, "open"), [(B, "open", "usb")])
        self.assertEqual(self.world.of(A, "open"), [])

    async def test_location_never_moves_to_another_phone(self):
        self.world.usb = [A]
        self.start({"selected": A, "names": {A: "A", B: "B"}})
        await self.settle()
        self.wanted.update((25.0, 121.0))
        await self.settle()
        self.world.usb, self.world.wifi = [B], [B]  # A disappears while B is right there
        await self.settle()
        self.assertEqual([c for c in self.world.calls if c[0] == B], [])
        self.assertEqual(self.state(), "choose")
        self.world.wifi = [A, B]  # A returns over Wi-Fi: its location is put back
        await self.settle()
        self.assertEqual(self.world.calls[-2:], [(A, "open", "wifi"), (A, "set", 25.0)])

    async def test_switching_restores_the_old_phone_first(self):
        self.world.usb = [A, B]
        self.start({"selected": A, "names": {A: "A", B: "B"}})
        await self.settle()
        self.wanted.update((25.0, 121.0))
        await self.settle()
        self.wanted.select(B)
        await self.settle()
        self.assertEqual(self.world.calls[-2:], [(A, "clear"), (B, "open", "usb")])
        self.assertEqual(self.world.of(B, "set"), [])

    async def test_forgetting_the_chosen_phone(self):
        self.world.wifi = [A, B]
        self.start({"selected": A, "names": {A: "A", B: "B", "C": "C"}})
        await self.settle()
        self.wanted.update((25.0, 121.0))
        await self.settle()
        self.wanted.forget(A)
        await self.settle()
        self.assertEqual(self.world.calls[-1], (A, "clear"))
        self.assertEqual((self.state(), list(self.registry.names)), ("choose", [B, "C"]))

    async def test_switching_interrupts_a_slow_connection(self):
        self.world.usb = [A, B]
        self.start({"selected": A, "names": {A: "A", B: "B"}})
        slow = self.world.session_type()

        async def hang(session):
            if session.udid == A:
                await asyncio.sleep(60)
            self.world.calls.append((session.udid, "open", session.link))

        slow.open = hang
        self.task.cancel()
        self.task = asyncio.create_task(h.device_loop(self.wanted, slow))
        await self.settle()
        self.wanted.select(B)
        await self.settle()
        self.assertEqual(self.world.of(B, "open"), [(B, "open", "usb")])

    async def test_reads_the_list_of_version_1_1(self):
        self.world.wifi = [A]
        self.start([A])
        await self.settle()
        self.assertEqual((self.state(), self.registry.selected), ("ready", A))


if __name__ == "__main__":
    unittest.main()
