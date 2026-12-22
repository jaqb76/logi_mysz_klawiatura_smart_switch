"""Read-only check: what is on the dongle, its channel, and the Easy-Switch keys."""
from boltlib import Bolt, HidppError

b = Bolt()
for dev in range(1, 7):
    try:
        name = b.name(dev)
    except HidppError as e:
        print(dev, "-", e)
        continue
    n, cur = b.host(dev)
    print(f"{dev}: {name}, kanal {cur} z {n}")
    try:
        for cid, flags, extra in b.keys(dev):
            if 0xD1 <= cid <= 0xD3:
                print(f"   klawisz Easy-Switch 0x{cid:02x} flags=0x{flags:02x} extra=0x{extra:02x} "
                      f"przechwytywalny={bool(flags & 0x20)}")
    except HidppError as e:
        print("   klawisze:", e)
