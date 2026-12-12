"""Label the jplephem excerpt as a project derivative under NAIF redistribution rules."""
import struct
import sys
from pathlib import Path

path = Path(sys.argv[1])
data = bytearray(path.read_bytes())
first, last = struct.unpack_from("<ii", data, 76)
assert data[88:96] == b"LTL-IEEE" and first == last and first > 2
producer = b"Orbital Dynamics project maintainers"
data[16:76] = producer.ljust(60)
comments = producer + b": DE440s window excerpt. See adjacent README.md.\0\x04"
data[1024:(first - 1) * 1024] = comments.ljust((first - 2) * 1024, b"\0")
count = int(struct.unpack_from("<d", data, (first - 1) * 1024 + 16)[0])
for i in range(count):
    offset = first * 1024 + i * 40
    data[offset:offset + 40] = ("Orbital Dynamics excerpt %d" % i).encode().ljust(40)
path.write_bytes(data)
