"""Чтение заголовка GGUF: архитектура, имя, число слоёв/экспертов — без загрузки весов."""
import struct

# типы значений GGUF
_FMT = {0: "B", 1: "b", 2: "H", 3: "h", 4: "I", 5: "i", 6: "f", 7: "?", 10: "Q", 11: "q", 12: "d"}
_STR, _ARR = 8, 9
WANT = ("general.architecture", "general.name", "block_count", "expert_count", "expert_used_count",
        "context_length", "full_attention_interval", "nextn_predict_layers",
        "attention.head_count_kv", "attention.key_length", "attention.value_length")
# Тензоры, которые движок не кладёт в GPU: входные эмбеддинги всегда на CPU,
# а таблицу PLE (n-граммы, 11–21 ГиБ) --lazy-mode auto читает с диска построчно (только с mmap, от 4 ГиБ).
CPU_ONLY = ("token_embd.weight", "per_layer_token_embd.weight")
LAZY_MIN = 4 * 2**30


def read_header(path, max_kv=200):
    """{'arch', 'name', 'block_count', ...}; пустой dict, если файл не GGUF."""
    out = {}
    try:
        with open(path, "rb") as f:
            if f.read(4) != b"GGUF":
                return out
            ver, = struct.unpack("<I", f.read(4))
            if ver < 2:
                return out
            _n_tensors, n_kv = struct.unpack("<QQ", f.read(16))

            def rstr():
                n, = struct.unpack("<Q", f.read(8))
                return f.read(n).decode("utf-8", "replace")

            def rval(t):
                if t == _STR:
                    return rstr()
                if t == _ARR:
                    et, n = struct.unpack("<IQ", f.read(12))
                    if et == _STR:
                        for _ in range(n):
                            f.seek(struct.unpack("<Q", f.read(8))[0], 1)
                    else:
                        f.seek(struct.calcsize("<" + _FMT[et]) * n, 1)
                    return None
                fmt = "<" + _FMT[t]
                return struct.unpack(fmt, f.read(struct.calcsize(fmt)))[0]

            for _ in range(min(n_kv, max_kv)):
                key = rstr()
                t, = struct.unpack("<I", f.read(4))
                val = rval(t)
                for w in WANT:
                    if key == w or key.endswith("." + w) and not key.startswith("general."):
                        out[w] = val
    except (OSError, struct.error, KeyError, UnicodeDecodeError):
        pass
    if "general.architecture" in out:
        out["arch"] = out.pop("general.architecture")
    if "general.name" in out:
        out["name"] = out.pop("general.name")
    return out


def tensor_bytes(path):
    """{имя тензора: байт} по смещениям в заголовке GGUF; пустой dict, если не читается."""
    out = {}
    try:
        with open(path, "rb") as f:
            if f.read(4) != b"GGUF":
                return out
            ver, = struct.unpack("<I", f.read(4))
            if ver < 2:
                return out
            n_tensors, n_kv = struct.unpack("<QQ", f.read(16))

            def rstr():
                n, = struct.unpack("<Q", f.read(8))
                return f.read(n).decode("utf-8", "replace")

            def skip(t):
                if t == _STR:
                    f.seek(struct.unpack("<Q", f.read(8))[0], 1)
                elif t == _ARR:
                    et, n = struct.unpack("<IQ", f.read(12))
                    if et == _STR:
                        for _ in range(n):
                            f.seek(struct.unpack("<Q", f.read(8))[0], 1)
                    else:
                        f.seek(struct.calcsize("<" + _FMT[et]) * n, 1)
                else:
                    f.seek(struct.calcsize("<" + _FMT[t]), 1)

            align = 32
            for _ in range(n_kv):
                key = rstr()
                t, = struct.unpack("<I", f.read(4))
                if key == "general.alignment" and t == 4:
                    align, = struct.unpack("<I", f.read(4))
                else:
                    skip(t)
            infos = []
            for _ in range(n_tensors):
                name = rstr()
                nd, = struct.unpack("<I", f.read(4))
                f.seek(8 * nd + 4, 1)
                off, = struct.unpack("<Q", f.read(8))
                infos.append((off, name))
            data = (f.tell() + align - 1) // align * align
            f.seek(0, 2)
            end = f.tell() - data
        infos.sort()
        for i, (off, name) in enumerate(infos):
            out[name] = (infos[i + 1][0] if i + 1 < len(infos) else end) - off
    except (OSError, struct.error, KeyError, UnicodeDecodeError):
        return {}
    return out


def cpu_only_bytes(paths):
    """Сколько байт модели (по всем её шардам) движок держит вне GPU — см. CPU_ONLY."""
    total = 0
    for p in paths:
        for name, n in tensor_bytes(p).items():
            if name == "token_embd.weight" or (name in CPU_ONLY and n >= LAZY_MIN):
                total += n
    return total


if __name__ == "__main__":
    import sys
    for p in sys.argv[1:]:
        print(p, read_header(p))
