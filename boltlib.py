"""Minimal HID++ access to a Logi Bolt receiver on Windows. Standard library only."""
import ctypes as C
import queue
import threading
import time
from ctypes import wintypes as W

VID, PID = 0x046D, 0xC548
SWID = 0x0B  # our software id, so replies to Options+ are not mistaken for ours
F_NAME, F_CHANGE_HOST, F_KEYS = 0x0005, 0x1814, 0x1B04

hid = C.WinDLL("hid")
setup = C.WinDLL("setupapi", use_last_error=True)
k32 = C.WinDLL("kernel32", use_last_error=True)
INVALID = C.c_void_p(-1).value


class GUID(C.Structure):
    _fields_ = [("a", W.DWORD), ("b", W.WORD), ("c", W.WORD), ("d", C.c_ubyte * 8)]


class IfData(C.Structure):
    _fields_ = [("cb", W.DWORD), ("guid", GUID), ("flags", W.DWORD), ("res", C.c_void_p)]


class Attr(C.Structure):
    _fields_ = [("size", W.ULONG), ("vid", W.USHORT), ("pid", W.USHORT), ("ver", W.USHORT)]


class Caps(C.Structure):
    _fields_ = [("usage", W.USHORT), ("page", W.USHORT), ("inlen", W.USHORT),
                ("outlen", W.USHORT), ("featlen", W.USHORT), ("rest", W.USHORT * 40)]


setup.SetupDiGetClassDevsW.restype = C.c_void_p
setup.SetupDiGetClassDevsW.argtypes = [C.POINTER(GUID), W.LPCWSTR, W.HWND, W.DWORD]
setup.SetupDiEnumDeviceInterfaces.argtypes = [C.c_void_p, C.c_void_p, C.POINTER(GUID), W.DWORD, C.POINTER(IfData)]
setup.SetupDiGetDeviceInterfaceDetailW.argtypes = [C.c_void_p, C.POINTER(IfData), C.c_void_p, W.DWORD, C.POINTER(W.DWORD), C.c_void_p]
setup.SetupDiDestroyDeviceInfoList.argtypes = [C.c_void_p]
k32.CreateFileW.restype = C.c_void_p
k32.CreateFileW.argtypes = [W.LPCWSTR, W.DWORD, W.DWORD, C.c_void_p, W.DWORD, W.DWORD, C.c_void_p]
k32.CloseHandle.argtypes = [C.c_void_p]
k32.ReadFile.argtypes = [C.c_void_p, C.c_void_p, W.DWORD, C.POINTER(W.DWORD), C.c_void_p]
k32.WriteFile.argtypes = [C.c_void_p, C.c_void_p, W.DWORD, C.POINTER(W.DWORD), C.c_void_p]
hid.HidD_GetAttributes.argtypes = [C.c_void_p, C.POINTER(Attr)]
hid.HidD_GetPreparsedData.argtypes = [C.c_void_p, C.POINTER(C.c_void_p)]
hid.HidP_GetCaps.argtypes = [C.c_void_p, C.POINTER(Caps)]
hid.HidD_FreePreparsedData.argtypes = [C.c_void_p]


def _open(path, access):
    h = k32.CreateFileW(path, access, 3, None, 3, 0, None)
    return None if h in (None, INVALID) else h


def _paths():
    g = GUID()
    hid.HidD_GetHidGuid(C.byref(g))
    devs = setup.SetupDiGetClassDevsW(C.byref(g), None, None, 0x12)
    i = 0
    try:
        while True:
            d = IfData()
            d.cb = C.sizeof(IfData)
            if not setup.SetupDiEnumDeviceInterfaces(devs, None, C.byref(g), i, C.byref(d)):
                return
            i += 1
            need = W.DWORD()
            setup.SetupDiGetDeviceInterfaceDetailW(devs, C.byref(d), None, 0, C.byref(need), None)
            buf = C.create_string_buffer(need.value)
            C.cast(buf, C.POINTER(W.DWORD))[0] = 8 if C.sizeof(C.c_void_p) == 8 else 6
            if setup.SetupDiGetDeviceInterfaceDetailW(devs, C.byref(d), buf, need, None, None):
                yield C.wstring_at(C.addressof(buf) + 4)
    finally:
        setup.SetupDiDestroyDeviceInfoList(devs)


def find_receiver():
    """Return {'short': path, 'long': path} for the receiver's vendor collections."""
    out = {}
    for p in _paths():
        if "vid_046d&pid_c548" not in p.lower():
            continue
        h = _open(p, 0)
        if not h:
            continue
        pre, caps = C.c_void_p(), Caps()
        if hid.HidD_GetPreparsedData(h, C.byref(pre)):
            hid.HidP_GetCaps(pre, C.byref(caps))
            hid.HidD_FreePreparsedData(pre)
            if caps.page == 0xFF00 and caps.usage in (1, 2):
                out["short" if caps.usage == 1 else "long"] = p
        k32.CloseHandle(h)
    return out


class HidppError(Exception):
    pass


class Bolt:
    def __init__(self):
        paths = find_receiver()
        if set(paths) != {"short", "long"}:
            raise HidppError("Nie znaleziono dongla Logi Bolt")
        self.listeners = []
        self.replies = queue.Queue()
        self.lock = threading.Lock()
        self.dead = threading.Event()
        self.features = {}
        RW = 0xC0000000
        self.w = {k: _open(p, RW) for k, p in paths.items()}
        self.r = {k: _open(p, RW) for k, p in paths.items()}
        if not all(self.w.values()) or not all(self.r.values()):
            raise HidppError("Nie mozna otworzyc dongla")
        for k, n in (("short", 7), ("long", 20)):
            threading.Thread(target=self._reader, args=(self.r[k], n), daemon=True).start()

    def _reader(self, h, n):
        buf = C.create_string_buffer(n)
        got = W.DWORD()
        while k32.ReadFile(h, buf, n, C.byref(got), None):
            data = buf.raw[: got.value]
            self.replies.put(data)
            for fn in self.listeners:
                fn(data)
        self.dead.set()

    def _write(self, data):
        got = W.DWORD()
        h = self.w["short" if data[0] == 0x10 else "long"]
        if not k32.WriteFile(h, bytes(data), len(data), C.byref(got), None):
            raise HidppError("Blad zapisu %d" % C.get_last_error())

    def request(self, dev, feat_index, func, params=b"", timeout=1.0, reply=True):
        fs = (func << 4) | SWID
        msg = bytes([0x11, dev, feat_index, fs]) + bytes(params)
        msg = msg.ljust(20, b"\0")
        with self.lock:
            while not self.replies.empty():
                self.replies.get_nowait()
            self._write(msg)
            if not reply:
                return b""
            end = time.monotonic() + timeout
            while (left := end - time.monotonic()) > 0:
                try:
                    d = self.replies.get(timeout=left)
                except queue.Empty:
                    break
                if d[1] != dev:
                    continue
                if d[2] == feat_index and d[3] == fs:
                    return d[4:]
                if d[2] in (0x8F, 0xFF) and d[3] == feat_index and d[4] == fs:
                    raise HidppError("Blad HID++ 0x%02x" % d[5])
        raise HidppError("Brak odpowiedzi")

    def feature(self, dev, fid):
        key = (dev, fid)
        if key not in self.features:
            idx = self.request(dev, 0, 0, fid.to_bytes(2, "big"))[0]
            if not idx:
                raise HidppError("Brak funkcji 0x%04x" % fid)
            self.features[key] = idx
        return self.features[key]

    def name(self, dev):
        f = self.feature(dev, F_NAME)
        n = self.request(dev, f, 0)[0]
        s = b""
        while len(s) < n:
            s += self.request(dev, f, 1, bytes([len(s)]))[:16]
        return s[:n].decode("ascii", "replace")

    def host(self, dev):
        """(number of channels, current channel 1..n)"""
        d = self.request(dev, self.feature(dev, F_CHANGE_HOST), 0)
        return d[0], d[1] + 1

    def set_host(self, dev, channel):
        # The device leaves at once, so it sends no reply.
        self.request(dev, self.feature(dev, F_CHANGE_HOST), 1, bytes([channel - 1]), reply=False)

    def keys(self, dev):
        f = self.feature(dev, F_KEYS)
        for i in range(self.request(dev, f, 0)[0]):
            d = self.request(dev, f, 1, bytes([i]))
            yield int.from_bytes(d[:2], "big"), d[4], d[8]
