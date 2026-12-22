"""Mysz idzie za klawiatura: klawisz Easy-Switch 1/2/3 na MX Keys przelacza tez MX Master.

Zapas: Ctrl+Alt+Shift+1/2 przelacza oba urzadzenia naraz.
Dziala tylko w strone "z tego komputera na inny".
"""
import ctypes as C
import queue
import sys
import threading
import time
from ctypes import wintypes as W
from pathlib import Path

from boltlib import F_KEYS, Bolt, HidppError

KEYBOARD, MOUSE = "MX Keys", "MX Master"
LOG = Path(__file__).with_name("easyswitch.log")
CIDS = {0xD1: 1, 0xD2: 2, 0xD3: 3}
events = queue.Queue()


def log(msg):
    line = time.strftime("%H:%M:%S ") + msg
    if sys.stdout:
        print(line, flush=True)
    if LOG.exists() and LOG.stat().st_size > 200_000:
        LOG.unlink()
    with LOG.open("a", encoding="utf-8") as f:
        f.write(line + "\n")


def hotkeys():
    u = C.WinDLL("user32", use_last_error=True)
    for ch in (1, 2):
        # MOD_ALT | MOD_CONTROL | MOD_SHIFT | MOD_NOREPEAT
        if not u.RegisterHotKey(None, ch, 0x4007, 0x30 + ch):
            log(f"Skrot Ctrl+Alt+Shift+{ch} jest zajety przez inny program")
    m = W.MSG()
    while u.GetMessageW(C.byref(m), None, 0, 0) > 0:
        if m.message == 0x0312:
            events.put(("hotkey", m.wParam))


class Switcher:
    def __init__(self):
        self.b = Bolt()
        self.kb = self.mouse = None
        self.armed = False
        self.b.listeners.append(self.on_report)

    def on_report(self, d):
        # Runs on the reader thread: only queue, never send from here.
        if d[0] == 0x10 and d[2] == 0x41:
            events.put(("link", d[1], not d[4] & 0x40))
        if d[1] in (self.kb, self.mouse) and d[2] < 0x80 and not d[3] & 0x0F:
            events.put(("raw", d.hex(" ")))
        if d[1] == self.kb and d[2] == self.b.features.get((self.kb, F_KEYS)) and d[3] == 0x20:
            cid = int.from_bytes(d[4:6], "big")
            if cid in CIDS:
                events.put(("key", CIDS[cid], d[6]))

    def find(self):
        for dev in range(1, 7):
            if dev in (self.kb, self.mouse):
                continue
            try:
                name = self.b.name(dev)
                self.b.host(dev)
            except HidppError:
                continue
            if name.startswith(KEYBOARD):
                self.kb = dev
                log(f"Klawiatura: {name} (pozycja {dev})")
            elif name.startswith(MOUSE):
                self.mouse = dev
                log(f"Mysz: {name} (pozycja {dev})")

    def arm(self):
        """Ask the keyboard to report its Easy-Switch keys (it still switches by itself)."""
        f = self.b.feature(self.kb, F_KEYS)
        for cid in CIDS:
            c = cid.to_bytes(2, "big")
            self.b.request(self.kb, f, 3, c + b"\x00\x00\x00\x03")
            state = self.b.request(self.kb, f, 2, c)
            if not state[5] & 1:
                raise HidppError("klawiatura nie wlaczyla powiadomien o klawiszach")
        self.armed = True
        log("Powiadomienia o klawiszach 1/2/3 wlaczone")

    def move(self, dev, label, ch):
        if dev is None:
            log(f"{label}: nie polaczona, pomijam")
            return
        try:
            if self.b.host(dev)[1] == ch:
                return
            self.b.set_host(dev, ch)
            log(f"{label} -> kanal {ch}")
        except HidppError as e:
            log(f"{label}: nie przelaczono ({e})")

    def run(self):
        retry = 0
        while not self.b.dead.is_set():
            if time.monotonic() > retry and (self.kb is None or self.mouse is None or not self.armed):
                retry = time.monotonic() + 10
                self.find()
                if self.kb and not self.armed:
                    try:
                        self.arm()
                    except HidppError as e:
                        log(f"Klawisze 1/2/3: {e}")
            try:
                ev = events.get(timeout=1)
            except queue.Empty:
                continue
            if ev[0] == "key":
                log(f"Klawisz {ev[1]} (stan {ev[2]})")
                self.move(self.mouse, "Mysz", ev[1])
            elif ev[0] == "raw":
                log("  komunikat: " + ev[1])
            elif ev[0] == "hotkey":
                log(f"Skrot: kanal {ev[1]}")
                self.move(self.mouse, "Mysz", ev[1])
                self.move(self.kb, "Klawiatura", ev[1])
            elif ev[0] == "link":
                who = {self.kb: "Klawiatura", self.mouse: "Mysz"}.get(ev[1], f"Pozycja {ev[1]}")
                log(f"{who}: {'polaczona' if ev[2] else 'rozlaczona'}")
                if ev[1] == self.kb:
                    self.armed = False
                    if ev[2]:
                        retry = 0


def main():
    k = C.WinDLL("kernel32", use_last_error=True)
    k.CreateMutexW(None, False, "easyswitch-mx")
    if C.get_last_error() == 183:
        log("Skrypt juz dziala")
        return
    threading.Thread(target=hotkeys, daemon=True).start()
    log("Start")
    while True:
        try:
            Switcher().run()
            log("Dongle odlaczony")
        except HidppError as e:
            log(str(e))
        time.sleep(5)


if __name__ == "__main__":
    main()
