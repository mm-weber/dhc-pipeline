
import struct, sys, os, json
def fnv64a(b):
    h = 0xcbf29ce484222325
    for x in b:
        h ^= x; h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return h
ps = 4096
buf = bytearray(ps * 4)
for i in range(2):
    off = ps * i
    struct.pack_into("<QHHI", buf, off, i, 0x04, 0, 0)
    meta = struct.pack("<IIIIQQQQQ", 0xED0CDAED, 2, ps, 0, 3, 0, 2, 4, i)
    buf[off+16:off+16+len(meta)] = meta
    struct.pack_into("<Q", buf, off+16+len(meta), fnv64a(meta))
struct.pack_into("<QHHI", buf, ps*2, 2, 0x10, 0, 0)
struct.pack_into("<QHHI", buf, ps*3, 3, 0x02, 0, 0)
d = sys.argv[1]; os.makedirs(d, exist_ok=True)
open(os.path.join(d, "trivy.db"), "wb").write(buf)
json.dump({"Version": 2, "NextUpdate": "2099-01-01T00:00:00Z", "UpdatedAt": "2026-12-15T00:00:00Z", "DownloadedAt": "2026-12-15T00:00:00Z"}, open(os.path.join(d, "metadata.json"), "w"))
