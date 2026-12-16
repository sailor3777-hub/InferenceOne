"""Пульт движка: настройки, запуск llama-server (движок из Unsloth Studio), разбор его лога, метрики железа."""
import json
import os
import re
import secrets
import shlex
import subprocess
import threading
import time

from PySide6.QtCore import Property, QObject, QTimer, QUrl, Signal, Slot

from .sysmon import SysMon, gpu_names, is_integrated

from .gguf import LAZY_MIN, cpu_only_bytes, read_header

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DATA_DIR = os.path.join(os.environ.get("APPDATA") or os.path.expanduser("~"), "InferenceOne")
SETTINGS = os.path.join(DATA_DIR, "settings.json")
KEYS_FILE = os.path.join(DATA_DIR, "api-keys.txt")   # токены для --api-key-file: не светятся ни в логе, ни в списке процессов
# Движки лежат рядом с программой: engine\ — ROCm/HIP (Radeon RX 6750 XT), engine-vulkan\ — Vulkan (MSI Claw, Arc 140V и всё прочее)
HIP_ENGINE = os.path.join(ROOT, "engine", "llama-server.exe")
VULKAN_ENGINE = os.path.join(ROOT, "engine-vulkan", "llama-server.exe")
GPUS = gpu_names()
UMA = any(is_integrated(n) for n in GPUS) and not any("radeon rx" in n.lower() for n in GPUS)   # память GPU = ОЗУ


def _pick_engine():
    want_hip = any("radeon" in n.lower() and not is_integrated(n) for n in GPUS)
    order = (HIP_ENGINE, VULKAN_ENGINE) if want_hip else (VULKAN_ENGINE, HIP_ENGINE)
    return next((p for p in order if os.path.isfile(p)), order[0])


DEFAULT_ENGINE = _pick_engine()
MODEL_REL = r"AtomicChat\Qwen4-35B-A3B-Uncensored-GGUF\Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf"
LLM_DIR = next((d for d in (r"E:\LLMs", r"C:\LLMs", r"D:\LLMs") if os.path.isdir(d)), r"C:\LLMs")

# Правила запуска, перенятые у Unsloth Studio (backend/core/inference/llama_cpp.py):
FIT_TARGET_MIB = 512            # запас видеопамяти, который --fit оставляет свободным
# Встроенная графика (MSI Claw, Arc 140V): «VRAM» — это та же ОЗУ, Vulkan лишь ограничивает её бюджетом (18 ГиБ).
# Ничего не резервируется заранее, но всё, что взял GPU, уже не достанется ОЗУ — и наоборот. Два режима:
#  • модель влезает в GPU целиком (Qwen3.8 14 ГиБ): грузим без mmap — веса живут только в GPU-памяти.
#    С mmap Windows держала бы ещё и страницы файла (замер: GPU 13.3 + страницы ~7 ГиБ, свободно 0.16 ГиБ,
#    3700 подкачек/с → 5 t/s);
#  • не влезает (Qwen4 36 ГиБ, из них 13 ГиБ PLE): -lm mmap --no-host --no-repack — PLE и эксперты на CPU
#    читаются из файла по мере надобности; GPU берёт не больше, чем позволяет реально свободная ОЗУ.
#    --no-repack обязателен: --no-host включает перепаковку CPU-экспертов в частную память (+9.5 ГиБ, которые
#    Windows не может вытеснить; замер 1M: загрузка 49 → 29 с, промпт 76 → 94 t/s, ответ 9.0 → 9.5 t/s).
#    Дальше упираемся в объём ОЗУ: на 1M KV 7.1 ГиБ + 23 ГиБ весов > 32 ГиБ, часть весов всегда с диска.
UMA_HEADROOM = 3 * 2**30        # ОЗУ, которую оставляем Windows и остальным программам
UMA_KV_ALLOWANCE = 2 * 2**30    # прикидка на KV-кэш и буферы вычислений, когда в заголовке нет размеров внимания
UMA_COMPUTE_ALLOWANCE = 512 * 2**20   # буферы вычислений сверх KV (замер Qwen4 70K: ~0.3 ГиБ)
KV_ELEM_BYTES = {"f16": 2.0, "bf16": 2.0, "f32": 4.0, "q8_0": 34 / 32, "q4_0": 18 / 32, "q4_1": 20 / 32,
                 "iq4_nl": 18 / 32, "q5_0": 22 / 32, "q5_1": 24 / 32}
# Таблицу PLE (Qwen4: 11–21 ГиБ) и token_embd движок в GPU не кладёт — в «влезает ли целиком» они не считаются.
# Замер Cyber Q3_K_M (28.6 ГБ, из них 11.2 ГиБ PLE), 70K: при --fit-target 4096 на CPU уходили gate-эксперты
# 28 слоёв (3 ГиБ) → 4.1 t/s; при 1024 вся модель в GPU → 18.1 t/s.
UMA_SPILL_PAGES = 8 * 2**30     # при «пролитой» модели: ОЗУ под страницы PLE/экспертов на CPU (+ запас Windows)
UMA_SPILL_FIT_TARGET_MIB = 4096 # и не меньше этого запаса для --fit (замер Qwen4 1M: 2048 → 9.0 t/s, 4096 → 10.2, 6144 → 8.6)
MTP_MIN_RESIDENT_SHARE = 0.5    # MTP окупается, только если в VRAM хотя бы половина экспертов
SPILLED_MTP_DRAFT_N_MAX = 1     # эксперты в ОЗУ: один черновой токен выигрывает, два — проигрывают
QWEN4_MTP_DRAFT_N_MAX = 2       # Qwen4 целиком в VRAM — глубина 2
# Свои замеры (Qwen4-35B-A3B Q4_K_M, RX 6750 XT 12 ГБ, KV q8_0), генерация t/s:
#   128K: 41.2 → 43.4 с MTP;  256K: 23.9 → 39.7 с MTP;  500K: 24.2 → 14.4 с MTP (MTP съедает кэш экспертов).
# Поэтому при кэше экспертов MTP включается и ниже порога Studio, но только до этого контекста:
MTP_SPILLED_MAX_CTX = 262144
CTX_STEPS = [2048, 4096, 8192, 16384, 32768, 65536, 100000, 131072, 262144, 524288, 1048576]
LOG_MAX = 4000
GB = 2 ** 30

DEFAULTS = {
    "folder": LLM_DIR,
    "model": os.path.join(LLM_DIR, MODEL_REL),
    # 128K — оптимум для RX 6750 XT: остаётся ~5 ГБ VRAM под кэш экспертов (37 t/s).
    # MSI Claw (Arc 140V, 32 ГБ): полный 1M — с KV q4_0 все 41 слой на GPU (KV 7.1 ГиБ), 89 t/s промпт / 10 t/s ответ
    "ctx": 1048576 if UMA else 131072,
    "address": "127.0.0.1:8080",
    "engine": DEFAULT_ENGINE,
    "threads": "",          # пусто — движок решает сам
    "gpuLayers": "auto",    # auto — --fit подбирает, что влезет в видеопамять
    "flashAttn": "on",
    "vision": "off",        # on — подключить mmproj-*.gguf из папки модели (он остаётся в ОЗУ)
    "moeCache": "auto",     # кэш горячих экспертов в VRAM; auto — для Qwen4, когда эксперты не влезли
    "mtp": "auto",          # встроенная MTP-голова; auto — правило Studio + замеры на RX 6750 XT (см. MTP_SPILLED_MAX_CTX)
    # сжатие контекста: q8_0 вдвое меньше f16 → больше VRAM под кэш экспертов.
    # На Claw q4_0: при q8_0 1M контекста влезает лишь 17–25 слоёв из 41 → промпт 42 t/s вместо 89
    "kvCache": "q4_0" if UMA else "q8_0",
    "reasoning": "on",
    "extra": "",
    "auth": "off",          # on — движок пускает только запросы с одним из токенов ниже
    "bearerToken": "",      # Authorization: Bearer <token>
    "accessToken": "",      # для харнессов с обязательным полем «Access token» (тоже Bearer или X-Api-Key)
}
ADV_KEYS = ("engine", "threads", "gpuLayers", "flashAttn", "vision", "moeCache", "mtp", "kvCache", "reasoning", "extra")
SRV_KEYS = ("auth", "bearerToken", "accessToken")

RE_CTX_SLOT = re.compile(r"n_ctx_slot = (\d+)")
RE_NEW_PROMPT = re.compile(r"task\.n_tokens = (\d+)")
RE_LIVE = re.compile(r"n_gen =\s*(\d+), tg =\s*([\d.]+) t/s")
RE_PROMPT = re.compile(r"prompt eval time =\s*[\d.]+ ms /\s*(\d+) tokens.*?([\d.]+) tokens per second")
RE_EVAL = re.compile(r"(?<!prompt )eval time =\s*[\d.]+ ms /\s*(\d+) tokens.*?([\d.]+) tokens per second")
RE_STOP = re.compile(r"stop processing: n_tokens = (\d+)")
RE_LISTEN = re.compile(r"listening on (http\S+)")
RE_LEVEL = re.compile(r"^[\d.]+ ([EWID]) ")
# Сброс драйвера видеокарты Windows (TDR): операция на GPU шла дольше порога, драйвер перезапущен
RE_GPU_RESET = re.compile(r"ROCm error|CUDA error|unspecified launch failure|hipErrorLaunchFailure|device lost|"
                          r"ErrorDeviceLost|VK_ERROR_DEVICE_LOST", re.I)
RE_SPLIT = re.compile(r"-(\d{5})-of-\d{5}\.gguf$", re.I)


def _is_local(address):
    """Адрес виден только с этого ПК?"""
    host = address.rpartition(":")[0].lower()
    return host == "localhost" or host.startswith("127.")


def _gb(b):
    return f"{b / GB:.1f}"


def _kill_with_us(pid):
    """Job Object с KILL_ON_JOB_CLOSE: если InferenceOne упадёт или его снимут, Windows сама убьёт движок."""
    import ctypes
    from ctypes import wintypes
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.CreateJobObjectW.restype = wintypes.HANDLE
    k32.OpenProcess.restype = wintypes.HANDLE

    class _Basic(ctypes.Structure):
        _fields_ = [("PerProcessUserTimeLimit", ctypes.c_int64), ("PerJobUserTimeLimit", ctypes.c_int64),
                    ("LimitFlags", wintypes.DWORD), ("MinimumWorkingSetSize", ctypes.c_size_t),
                    ("MaximumWorkingSetSize", ctypes.c_size_t), ("ActiveProcessLimit", wintypes.DWORD),
                    ("Affinity", ctypes.c_size_t), ("PriorityClass", wintypes.DWORD), ("SchedulingClass", wintypes.DWORD)]

    class _Ext(ctypes.Structure):
        _fields_ = [("Basic", _Basic), ("Io", ctypes.c_uint64 * 6), ("ProcessMemoryLimit", ctypes.c_size_t),
                    ("JobMemoryLimit", ctypes.c_size_t), ("PeakProcessMemoryUsed", ctypes.c_size_t),
                    ("PeakJobMemoryUsed", ctypes.c_size_t)]

    job = k32.CreateJobObjectW(None, None)
    info = _Ext()
    info.Basic.LimitFlags = 0x2000   # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    k32.SetInformationJobObject(job, 9, ctypes.byref(info), ctypes.sizeof(info))   # ExtendedLimitInformation
    h = k32.OpenProcess(0x0101, False, pid)   # PROCESS_TERMINATE | PROCESS_SET_QUOTA
    k32.AssignProcessToJobObject(job, h)
    k32.CloseHandle(h)
    return job   # держим хэндл открытым, пока жив InferenceOne


class Engine(QObject):
    changed = Signal()
    logLines = Signal(list)      # пачка строк [{t, c}] для панели LOG

    def __init__(self):
        super().__init__()
        self.cfg = dict(DEFAULTS)
        self._load()
        self.ctx_text = str(self.cfg["ctx"])
        self.state = "off"           # off | loading | ready | error
        self.msg, self.msg_color = "", "#ffd166"
        self.proc = None
        self.live_auth = []          # ключи, с которыми запущен текущий движок ([] — пускает всех)
        self.pending, self.lock = [], threading.Lock()
        self.reset_stats()
        self.mon = SysMon()
        self.hw = self.mon.sample()
        self.v_cache = {}
        self.models = []
        self.scan_models()
        self._rebuild()

        self.t_hw = QTimer(self, interval=1000, timeout=self._tick_hw)
        self.t_hw.start()
        self.t_log = QTimer(self, interval=120, timeout=self._flush_log)
        self.t_log.start()

    # ---------- настройки ----------
    def _load(self):
        try:
            with open(SETTINGS, encoding="utf-8") as f:
                self.cfg.update({k: v for k, v in json.load(f).items() if k in DEFAULTS})
        except (OSError, ValueError):
            pass
        eng = os.path.normcase(os.path.abspath(self.cfg["engine"]))
        ours = {os.path.normcase(HIP_ENGINE), os.path.normcase(VULKAN_ENGINE)}
        if (".unsloth" in eng or eng in ours or not os.path.isfile(eng)) and os.path.isfile(DEFAULT_ENGINE):
            self.cfg["engine"] = DEFAULT_ENGINE   # свой движок под эту машину: HIP на Radeon RX, Vulkan на Claw
        if not os.path.isfile(self.cfg["model"]) and os.path.isfile(DEFAULTS["model"]):
            self.cfg["folder"], self.cfg["model"] = DEFAULTS["folder"], DEFAULTS["model"]   # настройки с другого ПК

    def _save(self):
        os.makedirs(DATA_DIR, exist_ok=True)
        with open(SETTINGS, "w", encoding="utf-8") as f:
            json.dump(self.cfg, f, ensure_ascii=False, indent=2)

    def reset_stats(self):
        self.st = {"inTps": None, "inTok": 0, "outTps": None, "outTok": 0, "ctxUsed": 0, "ctxMax": 0, "url": ""}

    # ---------- состояние для QML ----------
    def _rebuild(self):
        hw, st, cfg = self.hw, self.st, self.cfg
        model = cfg["model"]
        size = next((float(m["size"].split()[0]) * GB for m in self.models if m["path"] == model), 0) or \
            (os.path.getsize(model) if os.path.isfile(model) else 0)
        ctx_max = st["ctxMax"] or int(cfg["ctx"])
        state_label = {"off": "OFFLINE", "loading": "LOADING", "ready": "ONLINE", "error": "ERROR"}[self.state]
        self.v_cache = {
            "folder": cfg["folder"],
            "modelName": os.path.basename(model) or "—",
            "modelInfo": (f"{size / GB:.1f} GB · {self._arch(model)}" if size else "file not found")
                         + (" · vision" if cfg["vision"] == "on" else ""),
            "modelOk": bool(size),
            "ctx": self.ctx_text,
            "address": cfg["address"],
            "state": self.state,
            "running": self.proc is not None,
            "vramFrac": hw["vram_used"] / hw["vram_total"] if hw["vram_total"] else 0,
            "vramText": f"{_gb(hw['vram_used'])} / {_gb(hw['vram_total'])} GB",
            "ramFrac": hw["ram_used"] / hw["ram_total"] if hw["ram_total"] else 0,
            "ramText": f"{_gb(hw['ram_used'])} / {_gb(hw['ram_total'])} GB",
            "gpu": hw["gpu"], "cpu": hw["cpu"],
            "inTps": "—" if st["inTps"] is None else f"{st['inTps']:.1f}",
            "inTok": f"{st['inTok']} tok · prompt",
            "outTps": "—" if st["outTps"] is None else f"{st['outTps']:.1f}",
            "outTok": f"{st['outTok']} tok · answer",
            "ctxFrac": min(1.0, st["ctxUsed"] / ctx_max) if ctx_max else 0,
            "ctxText": f"{st['ctxUsed']}",
            "ctxMaxText": f"{ctx_max}",
            "status": {
                "dot": {"off": "off", "loading": "warn", "ready": "ok", "error": "off"}[self.state],
                "label": state_label,
                "feed": (st["url"] + "/v1") if self.state == "ready" else "",
                "clock": time.strftime("%H:%M:%S"),
                "msg": self.msg, "msgColor": self.msg_color,
            },
            "adv": {k: cfg[k] for k in ADV_KEYS},
            "srv": dict({k: cfg[k] for k in SRV_KEYS}, host=cfg["address"].rpartition(":")[0],
                        port=cfg["address"].rpartition(":")[2]),
            # пока движок работает — его настоящая защита, а не то, что сохранено на следующий RUN
            "authOn": bool(self.live_auth if self.proc else self._keys()),
            "authOpen": not (self.live_auth if self.proc else self._keys()) and not _is_local(cfg["address"]),
        }
        self.changed.emit()

    def _arch(self, path):
        cache = self.__dict__.setdefault("_arch_cache", {})
        if path not in cache:
            cache[path] = read_header(path).get("arch", "?")
        return cache[path]

    @Property("QVariantMap", notify=changed)
    def v(self):
        return self.v_cache

    def say(self, msg, color="#ffd166"):
        self.msg, self.msg_color = msg, color
        self._rebuild()

    # ---------- модели ----------
    def scan_models(self):
        found = []
        folder = self.cfg["folder"]
        if os.path.isdir(folder):
            for root, dirs, files in os.walk(folder):
                if root[len(folder):].count(os.sep) >= 3:
                    dirs[:] = []
                for f in files:
                    if not f.lower().endswith(".gguf") or f.lower().startswith("mmproj"):
                        continue
                    part = RE_SPLIT.search(f)
                    if part and part.group(1) != "00001":
                        continue   # движку нужна только первая часть, остальные он найдёт сам
                    p = os.path.join(root, f)
                    try:
                        size = os.path.getsize(p)
                        if part:   # общий размер всех частей
                            stem = f[:part.start()]
                            size = sum(os.path.getsize(os.path.join(root, g)) for g in files
                                       if g.startswith(stem) and RE_SPLIT.search(g))
                        found.append({"path": p, "name": f, "size": f"{size / GB:.1f} GB", "dir": os.path.relpath(root, folder)})
                    except OSError:
                        pass
        self.models = sorted(found, key=lambda m: m["path"].lower())

    @Slot(result="QVariantList")
    def modelList(self):
        self.scan_models()
        return self.models

    @Slot(str)
    def setFolder(self, url):
        path = QUrl(url).toLocalFile() if url.startswith("file:") else url
        if path:
            self.cfg["folder"] = os.path.normpath(path)
            self._save()
            self.scan_models()
            self.say(f"{len(self.models)} models in folder", "#7fd8a4")

    @Slot(str)
    def pickModel(self, path):
        self.cfg["model"] = path
        self._save()
        self.say("model selected", "#7fd8a4")

    # ---------- контекст (поле ◀ ▶) ----------
    @Slot(str, int)
    def stepField(self, key, d):
        cur = self._ctx_value()
        if d > 0:
            nxt = next((s for s in CTX_STEPS if s > cur), CTX_STEPS[-1])
        else:
            nxt = next((s for s in reversed(CTX_STEPS) if s < cur), CTX_STEPS[0])
        self.ctx_text = str(nxt)
        self.cfg["ctx"] = nxt
        self._save()
        self._rebuild()

    @Slot(str, str)
    def editField(self, key, text):
        self.ctx_text = re.sub(r"\D", "", text)

    @Slot(str)
    def blurField(self, key):
        val = max(512, min(1048576, self._ctx_value()))
        self.ctx_text = str(val)
        self.cfg["ctx"] = val
        self._save()
        self._rebuild()

    def _ctx_value(self):
        try:
            return int(self.ctx_text)
        except ValueError:
            return int(self.cfg["ctx"])

    @Slot(str)
    def setAddress(self, text):
        text = text.strip()
        if re.fullmatch(r"[\w.\-]+:\d{2,5}", text):
            self.cfg["address"] = text
            self._save()
            self.say("address saved" + (" — applies on next RUN" if self.proc else ""), "#7fd8a4")
        else:
            self.say("address must look like 127.0.0.1:8080", "#d9474f")

    @Slot("QVariantMap")
    def saveAdvanced(self, adv):
        for k in ADV_KEYS:
            if k in adv:
                self.cfg[k] = str(adv[k]).strip()
        self._save()
        self.say("advanced saved" + (" — applies on next RUN" if self.proc else ""), "#7fd8a4")

    @Slot("QVariantMap")
    def saveServer(self, srv):
        port = str(srv.get("port", "")).strip()
        if not port.isdigit() or not 1 <= int(port) <= 65535:
            self.say("port must be a number 1–65535", "#d9474f")
            return
        tokens = {k: re.sub(r"\s", "", str(srv.get(k, ""))) for k in ("bearerToken", "accessToken")}
        auth = "on" if srv.get("auth") == "on" else "off"
        if auth == "on" and not any(tokens.values()):
            self.say("auth is on — set at least one token", "#d9474f")
            return
        if any("," in t for t in tokens.values()):
            self.say("tokens cannot contain commas", "#d9474f")
            return
        if any(t.startswith("#") for t in tokens.values()):
            self.say("tokens cannot start with #", "#d9474f")   # в --api-key-file это комментарий: ключ бы пропал
            return
        host = str(srv.get("host", "")).strip() or self.cfg["address"].rpartition(":")[0] or "127.0.0.1"
        if not re.fullmatch(r"[\w.\-]+", host):
            self.say("pick an interface", "#d9474f")
            return
        self.cfg.update(tokens, auth=auth, address=f"{host}:{port}")
        self._save()
        if self.proc and self._keys() != self.live_auth:
            self.say("saved, NOT active yet — EJECT and RUN", "#f0a020")   # работающий движок ключи не перечитывает
        elif auth == "off" and any(tokens.values()):
            self.say("saved — auth is OFF, token is ignored", "#f0a020")
        elif not self._keys() and not _is_local(self.cfg["address"]):
            self.say("saved — network address needs auth ON", "#f0a020")
        else:
            self.say("server settings saved" + (" — applies on next RUN" if self.proc else ""), "#7fd8a4")

    @Slot(result="QVariantList")
    def interfaces(self):
        """Живой список IPv4-адресов: все интерфейсы, loopback, затем включённые адаптеры."""
        from PySide6.QtNetwork import QAbstractSocket, QNetworkInterface
        out = [{"ip": "0.0.0.0", "name": "All interfaces (LAN + local)"},
               {"ip": "127.0.0.1", "name": "Loopback (this PC only)"}]
        up = QNetworkInterface.InterfaceFlag.IsUp | QNetworkInterface.InterfaceFlag.IsRunning
        for itf in QNetworkInterface.allInterfaces():
            if (itf.flags() & up) != up or itf.type() == QNetworkInterface.InterfaceType.Loopback:
                continue
            for e in itf.addressEntries():
                ip = e.ip()
                if ip.protocol() == QAbstractSocket.NetworkLayerProtocol.IPv4Protocol and not ip.isLoopback():
                    out.append({"ip": ip.toString(), "name": itf.humanReadableName()})
        host = self.cfg["address"].rpartition(":")[0]
        if host and all(i["ip"] != host for i in out):
            out.append({"ip": host, "name": "saved — interface not found now"})
        return out

    @Slot(result=str)
    def newToken(self):
        return "sk-" + secrets.token_urlsafe(32)

    def _keys(self):
        """Токены, которые движок должен требовать; пусто — проверка выключена."""
        if self.cfg["auth"] != "on":
            return []
        return list(dict.fromkeys(self.cfg[k] for k in ("bearerToken", "accessToken") if self.cfg[k]))

    def _auth_args(self):
        """Токены уходят движку файлом: в логе и в командной строке процесса их нет."""
        keys = self._keys()
        if not keys:
            return []
        os.makedirs(DATA_DIR, exist_ok=True)
        with open(KEYS_FILE, "w", encoding="utf-8") as f:
            f.write("# InferenceOne — written on every RUN from SERVER SETTINGS\n" + "\n".join(keys) + "\n")
        return ["--api-key-file", KEYS_FILE]

    # ---------- движок ----------
    def _model_files(self):
        m = self.cfg["model"]
        part = RE_SPLIT.search(os.path.basename(m))
        if not part:
            return [m]
        d, stem = os.path.dirname(m), os.path.basename(m)[:part.start()]
        return [os.path.join(d, g) for g in sorted(os.listdir(d)) if g.startswith(stem) and RE_SPLIT.search(g)]

    def _model_bytes(self):
        return sum(os.path.getsize(p) for p in self._model_files())

    def _kv_bytes(self, hdr, ctx):
        """KV-кэш + буферы вычислений по заголовку; None — если размеров внимания в заголовке нет."""
        n_layer, n_kv = hdr.get("block_count"), hdr.get("attention.head_count_kv")
        k_len, v_len = hdr.get("attention.key_length"), hdr.get("attention.value_length")
        if not all(isinstance(x, int) and x > 0 for x in (n_layer, n_kv, k_len, v_len)):
            return None
        every = hdr.get("full_attention_interval") or 1    # гибриды Qwen: полное внимание — каждый N-й слой
        kv = (self.cfg.get("kvCache") or "f16") if self.cfg["flashAttn"] != "off" else "f16"
        per_tok = n_layer // every * n_kv * (k_len + v_len) * KV_ELEM_BYTES.get(kv, 2.0)
        return int(per_tok * int(ctx)) + UMA_COMPUTE_ALLOWANCE

    def _args(self):
        """Командная строка движка — по тем же правилам, что у Unsloth Studio."""
        c = self.cfg
        hdr = read_header(c["model"])
        arch = hdr.get("arch", "")
        qwen4 = arch == "qwen4exp" and any(str(n).lower().startswith("qwen4")
                                          for n in (hdr.get("name", ""), os.path.basename(c["model"])))
        moe = (hdr.get("expert_count") or 0) > 0
        host, _, port = c["address"].rpartition(":")
        ctx = str(c["ctx"])
        a = [c["engine"], "-m", c["model"], "--host", host, "--port", port,
             "-c", ctx, "--parallel", "1", "--no-context-shift",
             "--flash-attn", c["flashAttn"] or "on", "--jinja", "--no-webui",
             "--cache-ram", "0" if UMA else "auto",   # на Claw ОЗУ нужна под страницы экспертов
             "--reasoning", c["reasoning"] or "on"]
        lazy = cpu_only_bytes(self._model_files())     # PLE и token_embd: в GPU не попадают
        size = self._model_bytes() - lazy
        fit_target = FIT_TARGET_MIB
        self._uma_mode = None
        if UMA:
            self.hw = self.mon.sample() if hasattr(self, "mon") else self.hw   # свежий замер: сколько ОЗУ свободно сейчас
            fit_target, self._uma_mode = self._uma_layout(size, self._kv_bytes(hdr, ctx))
            # PLE читается построчно только при mmap: без него таблица на 11–21 ГиБ легла бы в ОЗУ целиком
            if self._uma_mode == "spill" or lazy >= LAZY_MIN:
                a += ["--load-mode", "mmap", "--no-host", "--no-repack"]
            else:
                a += ["--load-mode", "none"]   # веса только в GPU-памяти, без второй копии в страницах файла
        auto_layers = c["gpuLayers"].lower() in ("", "auto")
        if auto_layers:
            # --fit раскладывает слои/экспертов по VRAM и ОЗУ сам; --fit-ctx не даёт ему урезать контекст
            a += ["--fit", "on", "--fit-ctx", ctx, "--fit-target", str(fit_target)]
        else:
            a += ["-ngl", c["gpuLayers"], "--fit", "off"]
        if c["threads"]:
            a += ["-t", c["threads"]]
        if qwen4:
            a += ["--chat-template-kwargs", '{"preserve_thinking": true}']

        # оценка, какая доля модели поместится в VRAM (у MoE почти весь вес — эксперты)
        vram = self.hw.get("vram_total") or 0
        resident = min(1.0, max(0.0, (vram - fit_target * 2**20 - 3 * GB) / size)) if size and vram else 0.0
        spills = resident < 1.0

        # кэш горячих экспертов: Studio включает его для Qwen4 всегда, когда эксперты не влезли в VRAM
        mc = c["moeCache"]
        # на встроенной графике (UMA) «VRAM» — та же ОЗУ: кэш лишь задублирует экспертов, поэтому auto = выкл.
        expert_cache = moe and auto_layers and (mc == "on" or (mc == "auto" and qwen4 and spills and not UMA))
        if expert_cache:
            a += ["--moe-cache-mib", "auto"]

        # сжатый KV-кэш (квантованный V требует flash attention)
        kv = c.get("kvCache") or "f16"
        if kv != "f16" and c["flashAttn"] != "off":
            a += ["--cache-type-k", kv, "--cache-type-v", kv]

        # MTP: голова встроена в GGUF (nextn_predict_layers); при «пролитых» экспертах — глубина 1.
        # Правило Studio — от ½ экспертов в VRAM; по замерам с кэшем экспертов выигрывает и ниже, до 256K контекста.
        has_head = (hdr.get("nextn_predict_layers") or 0) > 0
        mtp = c["mtp"]
        # MSI Claw (1M, q4_0): без MTP 10.2 t/s, глубина 1 — 6.7, глубина 2 — 5.4 → на встроенной графике auto = выкл.
        auto_on = not UMA and (resident >= MTP_MIN_RESIDENT_SHARE or (expert_cache and int(c["ctx"]) <= MTP_SPILLED_MAX_CTX))
        if has_head and (mtp == "on" or (mtp == "auto" and auto_on)):
            depth = SPILLED_MTP_DRAFT_N_MAX if spills else (QWEN4_MTP_DRAFT_N_MAX if qwen4 else 2)
            a += ["--spec-type", "draft-mtp", "--spec-draft-n-max", str(depth)]
        else:
            a += ["--spec-type", "none"]

        if c["vision"] == "on":
            d = os.path.dirname(c["model"])
            mm = sorted(f for f in os.listdir(d) if f.lower().startswith("mmproj") and f.lower().endswith(".gguf"))
            if mm:
                a += ["--mmproj", os.path.join(d, mm[0]), "--no-mmproj-offload"]   # картиночный модуль — в ОЗУ
        a += self._auth_args()
        if c["extra"]:
            a += shlex.split(c["extra"], posix=False)
        backend = "Vulkan" if "engine-vulkan" in c["engine"].lower() else "HIP" if os.path.normcase(c["engine"]) == os.path.normcase(HIP_ENGINE) else "custom"
        uma = {"full": " · iGPU: whole model in GPU memory", "spill": " · iGPU: part of the model read from file"}.get(self._uma_mode, "")
        self._plan = (f"{arch or '?'} · {backend}{uma} · fit target {fit_target} MiB · "
                      f"RAM free {_gb(self.hw['ram_total'] - self.hw['ram_used'])} GB · {resident:.0%} in VRAM (est.)"
                      + (" · auth on" if "--api-key-file" in a else ""))
        return a

    def _uma_layout(self, size, kv_bytes=None):
        """Встроенная графика: (--fit-target в МиБ, режим 'full' | 'spill') по реально свободной ОЗУ."""
        hw = self.hw
        avail = max(0, hw["ram_total"] - hw["ram_used"])           # свободная ОЗУ (вместе с вытесняемым standby)
        gpu_free = max(0, hw["vram_total"] - hw["vram_used"])      # остаток бюджета Vulkan
        if self.cfg["vision"] == "on":
            avail -= 1 * GB    # mmproj остаётся в ОЗУ (--no-mmproj-offload): бюджет Vulkan он не трогает, только ОЗУ
        budget = min(gpu_free - FIT_TARGET_MIB * 2**20, avail - UMA_HEADROOM)   # сколько GPU может взять, не душа ОЗУ
        if size + (UMA_KV_ALLOWANCE if kv_bytes is None else kv_bytes) <= budget:
            return max(FIT_TARGET_MIB, int((gpu_free - budget) / 2**20)), "full"
        gpu_max = avail - UMA_SPILL_PAGES
        return max(UMA_SPILL_FIT_TARGET_MIB, int((gpu_free - gpu_max) / 2**20)), "spill"

    @Slot()
    def run(self):
        if self.proc:
            self.say("already running — EJECT first", "#ffd166")
            return
        if not os.path.isfile(self.cfg["engine"]):
            self.say("engine not found — set it in ADVANCED", "#d9474f")
            return
        if not os.path.isfile(self.cfg["model"]):
            self.say("model file not found — pick a MODEL", "#d9474f")
            return
        if self.cfg["auth"] == "on" and not (self.cfg["bearerToken"] or self.cfg["accessToken"]):
            self.say("auth is on but no token — open SERVER SETTINGS", "#d9474f")
            return
        if not self._keys() and not _is_local(self.cfg["address"]):
            self.say("network address without auth — SERVER SETTINGS", "#d9474f")   # иначе движок открыт всей сети
            return
        args = self._args()
        self.reset_stats()
        self.gpu_reset = False
        self._push([{"t": "> " + subprocess.list2cmdline(args), "c": "#ffd166"},
                    {"t": "# " + self._plan, "c": "#ffd166"}])
        try:
            self.proc = subprocess.Popen(args, cwd=os.path.dirname(self.cfg["engine"]), stdout=subprocess.PIPE,
                                         stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                         creationflags=subprocess.CREATE_NO_WINDOW)
        except OSError as e:
            self.state = "error"
            self.say(f"start failed: {e}", "#d9474f")
            return
        self.live_auth = self._keys()
        try:
            self._job = _kill_with_us(self.proc.pid)
        except OSError:
            pass
        self.state = "loading"
        self.say("loading model…")
        threading.Thread(target=self._reader, args=(self.proc,), daemon=True).start()
        if self._other_engines():
            self._push([{"t": "! another llama-server is running (Unsloth Studio?) — it holds VRAM", "c": "#f0a020"}])

    def _other_engines(self):
        try:
            out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq llama-server.exe", "/FO", "CSV", "/NH"],
                                 capture_output=True, text=True, errors="replace",   # немецкая Windows: «ü» в ответе
                                 creationflags=subprocess.CREATE_NO_WINDOW).stdout or ""
            pids = re.findall(r'"llama-server\.exe","(\d+)"', out)
            return [p for p in pids if not self.proc or int(p) != self.proc.pid]
        except OSError:
            return []

    def _reader(self, proc):
        buf = b""
        while True:
            chunk = proc.stdout.read1(65536) if hasattr(proc.stdout, "read1") else proc.stdout.read(4096)
            if not chunk:
                break
            buf += chunk
            *lines, buf = re.split(rb"\r?\n|\r", buf)
            if lines:
                with self.lock:
                    self.pending.extend(l.decode("utf-8", "replace") for l in lines if l.strip())
        code = proc.wait()
        with self.lock:
            if buf.strip():
                self.pending.append(buf.decode("utf-8", "replace"))
            self.pending.append(("__exit__", proc, code))

    def _flush_log(self):
        with self.lock:
            items, self.pending = self.pending, []
        if not items:
            return
        out, dirty = [], False
        for it in items:
            if isinstance(it, tuple):
                _, proc, code = it
                if proc is self.proc:
                    self.proc = None
                    if self.state != "off":   # не по EJECT
                        self.state = "error" if code else "off"
                        if getattr(self, "gpu_reset", False):
                            self.msg, self.msg_color = "GPU driver reset (TDR) — press RUN", "#f0a020"
                            out.append({"t": "! the graphics driver timed out and Windows restarted it. "
                                             "Nothing is damaged: press RUN to load the model again.", "c": "#f0a020"})
                        elif code:
                            self.msg, self.msg_color = f"engine exited with code {code}", "#d9474f"
                        else:
                            self.msg, self.msg_color = "engine stopped", "#ffd166"
                    out.append({"t": f"— engine exited ({code})", "c": "#4f8a69"})
                    dirty = True
                continue
            dirty |= self._parse(it)
            lvl = RE_LEVEL.match(it)
            if lvl:   # движок сам помечает уровень: «<время> E|W|I …»
                col = {"E": "#d9474f", "W": "#f0a020"}.get(lvl.group(1), "#7fd8a4")
            else:
                low = it.lower()
                col = "#d9474f" if ("error" in low or "failed" in low) else "#f0a020" if "warn" in low else "#7fd8a4"
            out.append({"t": it, "c": col})
        self._push(out)
        if dirty:
            self._rebuild()

    def _push(self, lines):
        if lines:
            self.logLines.emit(lines)

    def _parse(self, line):
        st = self.st
        if RE_GPU_RESET.search(line):
            self.gpu_reset = True
        if m := RE_LIVE.search(line):
            st["outTok"], st["outTps"] = int(m.group(1)), float(m.group(2))
            st["ctxUsed"] = st["inTok"] + st["outTok"]
        elif m := RE_PROMPT.search(line):
            st["inTok"], st["inTps"] = int(m.group(1)), float(m.group(2))
        elif m := RE_EVAL.search(line):
            st["outTok"], st["outTps"] = int(m.group(1)), float(m.group(2))
        elif m := RE_STOP.search(line):
            st["ctxUsed"] = int(m.group(1))
            if self.state == "ready":
                self.msg, self.msg_color = "idle", "#4f8a69"
        elif m := RE_NEW_PROMPT.search(line):
            st["inTok"], st["outTok"], st["outTps"] = int(m.group(1)), 0, None
            st["ctxUsed"] = st["inTok"]
            self.msg, self.msg_color = "generating…", "#ffd166"
            m2 = RE_CTX_SLOT.search(line)
            if m2:
                st["ctxMax"] = int(m2.group(1))
        elif m := RE_CTX_SLOT.search(line):
            st["ctxMax"] = int(m.group(1))
        elif m := RE_LISTEN.search(line):
            st["url"] = m.group(1)
            self.state = "ready"
            self.msg, self.msg_color = "model loaded", "#7fd8a4"
        else:
            return False
        return True

    @Slot()
    def eject(self):
        if not self.proc:
            self.say("nothing loaded")
            return
        self.state = "off"
        self._kill()
        self.reset_stats()
        self.say("model ejected — VRAM freed", "#7fd8a4")

    def _kill(self):
        p = self.proc
        if p and p.poll() is None:
            p.kill()
            try:
                p.wait(5)
            except subprocess.TimeoutExpired:
                pass

    @Slot()
    def shutdown(self):
        self.state = "off"
        self._kill()

    @Slot()
    def exitApp(self):
        from PySide6.QtGui import QGuiApplication
        self.shutdown()
        QGuiApplication.quit()

    # ---------- железо ----------
    def _tick_hw(self):
        self.hw = self.mon.sample()
        self._rebuild()
