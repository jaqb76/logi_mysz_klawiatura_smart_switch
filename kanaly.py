"""Read-only: which computer each device has stored on channels 1-3 (HID++ 0x1815)."""
from boltlib import Bolt, HidppError

b = Bolt()
for dev in range(1, 7):
    try:
        name = b.name(dev)
        n, cur = b.host(dev)
        f = b.feature(dev, 0x1815)
    except HidppError:
        continue
    print(f"{name} (aktywny kanal {cur})")
    for h in range(n):
        try:
            d = b.request(dev, f, 1, bytes([h]))
            host = b""
            while len(host) < d[4]:
                part = b.request(dev, f, 3, bytes([h, len(host)]))[2:16]
                host += part
            print(f"  {h + 1}: sparowany={d[1]} typ={d[2]} nazwa={host[:d[4]].decode('utf-8', 'replace')!r}")
        except HidppError as e:
            print(f"  {h + 1}: {e}")
