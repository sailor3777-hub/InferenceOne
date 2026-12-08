"""Чтение заголовка GGUF: архитектура, имя, число слоёв/экспертов — без загрузки весов."""
import struct

# типы значений GGUF
_FMT = {0: "B", 1: "b", 2: "H", 3: "h", 4: "I", 5: "i", 6: "f", 7: "?", 10: "Q", 11: "q", 12: "d"}
_STR, _ARR = 8, 9
WANT = ("general.architecture", "general.name", "block_count", "expert_count", "expert_used_count",
        "context_length", "full_attention_interval", "nextn_predict_layers")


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


if __name__ == "__main__":
    import sys
    for p in sys.argv[1:]:
        print(p, read_header(p))
