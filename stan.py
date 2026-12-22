"""Read-only: are Easy-Switch key notifications still enabled on the keyboard?"""
import time

from boltlib import F_KEYS, Bolt, HidppError

b = Bolt()
for dev in range(1, 7):
    try:
        name = b.name(dev)
        if not name.startswith("MX Keys"):
            continue
        f = b.feature(dev, F_KEYS)
        ver = b.request(dev, 0, 0, F_KEYS.to_bytes(2, "big"))
        print(name, "pozycja", dev, "indeks", f, "wersja funkcji", ver[2])
        for _ in range(3):
            for cid in (0xD1, 0xD2, 0xD3):
                print("  %02x:" % cid, b.request(dev, f, 2, cid.to_bytes(2, "big"))[:8].hex(" "))
            time.sleep(1)
    except HidppError as e:
        print(dev, e)
