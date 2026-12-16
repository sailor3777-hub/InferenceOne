"""Загрузка железа без сторонних библиотек: счётчики Windows (PDH), память — GlobalMemoryStatusEx.

VRAM и загрузка GPU берутся из тех же счётчиков, что показывает Диспетчер задач,
поэтому работают для любой видеокарты (в том числе AMD через ROCm/HIP).
"""
import ctypes
import re
import winreg
from ctypes import wintypes

_pdh = ctypes.WinDLL("pdh")
PDH_FMT_DOUBLE = 0x200
PDH_MORE_DATA = 0x800007D2


class _FmtValue(ctypes.Structure):
    _fields_ = [("CStatus", wintypes.DWORD), ("_pad", wintypes.DWORD), ("doubleValue", ctypes.c_double)]


class _FmtItem(ctypes.Structure):
    _fields_ = [("szName", wintypes.LPWSTR), ("FmtValue", _FmtValue)]


class _MemStatus(ctypes.Structure):
    _fields_ = [("dwLength", wintypes.DWORD), ("dwMemoryLoad", wintypes.DWORD),
                ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
                ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
                ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]


def _gpu_total_bytes():
    return _gpu_info()[0]


def gpu_names():
    return _gpu_info()[1]


def is_integrated(name):
    """Встроенная графика: память общая с ОЗУ (Intel Arc 1x0V / Iris / UHD, AMD Radeon 7x0M/8x0M/8060S)."""
    n = name.lower()
    if "intel" in n:
        return not re.search(r"arc\(tm\) [ab]\d{3}\b", n)   # A770 / B580 — дискретные
    if "radeon" in n:
        return not re.search(r"\b(rx|pro w)\b|radeon\(tm\) pro", n)
    return False


def _gpu_info():
    """(объём видеопамяти самой большой видеокарты, [имена адаптеров]) — из реестра драйвера."""
    best, names = 0, []
    path = r"SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"
    try:
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, path) as cls:
            i = 0
            while True:
                try:
                    sub = winreg.EnumKey(cls, i)
                except OSError:
                    break
                i += 1
                try:
                    with winreg.OpenKey(cls, sub) as k:
                        try:
                            names.append(str(winreg.QueryValueEx(k, "DriverDesc")[0]))
                        except OSError:
                            pass
                        v, _ = winreg.QueryValueEx(k, "HardwareInformation.qwMemorySize")
                        if isinstance(v, bytes):
                            v = int.from_bytes(v, "little")
                        best = max(best, int(v))
                except OSError:
                    pass
    except OSError:
        pass
    return best, names


class SysMon:
    def __init__(self):
        self.query = wintypes.HANDLE()
        self.ok = _pdh.PdhOpenQueryW(None, None, ctypes.byref(self.query)) == 0
        self.counters = {}
        if self.ok:
            for key, path in (("cpu", r"\Processor(_Total)\% Processor Time"),
                              ("gpu", r"\GPU Engine(*)\Utilization Percentage"),
                              ("vram", r"\GPU Adapter Memory(*)\Dedicated Usage"),
                              ("shared", r"\GPU Adapter Memory(*)\Shared Usage")):
                h = wintypes.HANDLE()
                if _pdh.PdhAddEnglishCounterW(self.query, path, None, ctypes.byref(h)) == 0:
                    self.counters[key] = h
            _pdh.PdhCollectQueryData(self.query)   # первый замер — точка отсчёта для процентов
        self.vram_total = _gpu_total_bytes()

    def _array(self, h):
        size, count = wintypes.DWORD(0), wintypes.DWORD(0)
        r = _pdh.PdhGetFormattedCounterArrayW(h, PDH_FMT_DOUBLE, ctypes.byref(size), ctypes.byref(count), None)
        if (r & 0xFFFFFFFF) != PDH_MORE_DATA:
            return []
        buf = (ctypes.c_byte * size.value)()
        r = _pdh.PdhGetFormattedCounterArrayW(h, PDH_FMT_DOUBLE, ctypes.byref(size), ctypes.byref(count), buf)
        if r != 0:
            return []
        items = ctypes.cast(buf, ctypes.POINTER(_FmtItem))
        return [(items[i].szName, items[i].FmtValue.doubleValue) for i in range(count.value) if items[i].FmtValue.CStatus in (0, 1)]

    def sample(self):
        """{'cpu': %, 'gpu': %, 'vram_used', 'vram_total', 'ram_used', 'ram_total'} — байты и проценты."""
        out = {"cpu": 0.0, "gpu": 0.0, "vram_used": 0, "vram_total": self.vram_total, "ram_used": 0, "ram_total": 0}
        if self.ok and _pdh.PdhCollectQueryData(self.query) == 0:
            if "cpu" in self.counters:
                v = self._array(self.counters["cpu"])
                out["cpu"] = v[0][1] if v else 0.0
            if "gpu" in self.counters:
                # Как в Диспетчере задач: суммируем по типу движка (3D, Compute…) и берём самый загруженный
                by_type = {}
                for name, val in self._array(self.counters["gpu"]):
                    m = re.search(r"engtype_(\w+)", name or "")
                    t = m.group(1) if m else "?"
                    by_type[t] = by_type.get(t, 0.0) + val
                out["gpu"] = min(100.0, max(by_type.values(), default=0.0))
            if "vram" in self.counters:
                vals = [v for _, v in self._array(self.counters["vram"])]
                out["vram_used"] = int(max(vals, default=0))   # одна карта — берём самый занятый адаптер
            if not out["vram_used"] and "shared" in self.counters:
                # встроенная графика (MSI Claw, Arc 140V): своей памяти нет, всё в «общей» — её и показываем
                out["vram_used"] = int(max((v for _, v in self._array(self.counters["shared"])), default=0))
        ms = _MemStatus()
        ms.dwLength = ctypes.sizeof(_MemStatus)
        if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(ms)):
            out["ram_total"] = ms.ullTotalPhys
            out["ram_used"] = ms.ullTotalPhys - ms.ullAvailPhys
        if not out["vram_total"]:
            out["vram_total"] = max(out["vram_used"], 1)
        return out


if __name__ == "__main__":
    import time
    m = SysMon()
    for _ in range(3):
        time.sleep(1)
        s = m.sample()
        print({k: (round(v / 2**30, 2) if "ram" in k else round(v, 1)) for k, v in s.items()})
