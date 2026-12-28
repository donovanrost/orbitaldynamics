"""Pack fixed field inputs and synthesis-only minute rows from the force study."""
from pathlib import Path
import struct
import sys

source, target = map(Path, sys.argv[1:])
coeff = (source / "coefficients").read_bytes()
assert len(coeff) == 16 * 232
data = bytearray(coeff[:16 * 154])
for index in range(4):
    axes = (source / f"axes{index}").read_bytes()
    pv = (source / f"full{index}").read_bytes()
    assert len(axes) == 72 and len(pv) == 1809 * 48
    # GPS seconds since J2000 noon. The padded UTC origin precedes row zero by 4 s.
    data.extend(struct.pack("<q", (820929600 + 18 + 4 + index * 7200) * 10**9))
    data.extend(axes)
    for k in range(4, 365, 60):
        data.extend(pv[48*k:48*(k+1)])
target.write_bytes(data)
