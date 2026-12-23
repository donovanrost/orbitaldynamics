"""Extract complete DE440 lunar orientation records covering 2000 through 2050."""
import hashlib
import math
from pathlib import Path
import struct
import sys

source = Path(sys.argv[1]).read_bytes()
digest = hashlib.sha256(source).hexdigest()
assert digest == "60cd55aa401ea2ea97360636f567554bfe4e37bb829f901b4460a455dfaf783f"
start, step, width, count = struct.unpack_from("<4d", source, (1280644-4)*8)
assert (step, width, count) == (691200, 32, 40000)
i = math.floor((-43200-start)/step)
j = math.ceil((51*365.25*86400-start)/step)
lo, hi = start+i*step, start+j*step
data = source[5120+256*i:5120+256*j] + struct.pack("<4d", lo, step, width, j-i)
# Preserve the file architecture and FTP sentinel. Replace comments and names.
header = bytearray(source[:1024])
header[16:76] = b"Orbital Dynamics lunar orientation excerpt".ljust(60)
last = 512 + len(data)//8
struct.pack_into("<iii", header, 76, 3, 3, last+1)
comment = (b"Produced by Orbital Dynamics project maintainers from DE440 lunar PA.\0"
           b"Unchanged complete records covering calendar years 2000 through 2050.\0"
           b"Parent moon_pa_de440_200625.bpc SHA256 " + digest.encode() + b"\0\4")
summary = struct.pack("<5d6i", 0, 0, 1, lo, hi, 31008, 1, 2, 513, last, 0)
out = (header + comment.ljust(1024, b"\0") + summary.ljust(1024, b"\0")
       + b"Orbital Dynamics PA excerpt".ljust(1024) + data)
out.extend(bytes(-len(out) % 1024))
Path(__file__).with_name("lunar-pa-2000-2050.bpc").write_bytes(out)
print(lo, hi, hashlib.sha256(out).hexdigest())
