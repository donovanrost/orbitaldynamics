"""Attribute a jplephem excerpt and generate geocentric TT-TDB reference rows."""
import struct
import sys
from pathlib import Path

import erfa
import numpy as np
from jplephem.spk import SPK


def attribute(path):
    data = bytearray(path.read_bytes())
    assert struct.unpack_from("<ii", data, 76) == (3, 3)
    producer = b"Orbital Dynamics project maintainers"
    data[16:76] = producer.ljust(60)
    data[1024:2048] = (producer + b": DE440t excerpt. See README.md.\0\x04").ljust(1024, b"\0")
    data[3072:3112] = b"Orbital Dynamics time excerpt".ljust(40)
    path.write_bytes(data)


full = len(sys.argv) > 1
path = Path(sys.argv[1] if full else "de440t-excerpt.bsp")
if not full:
    attribute(path)
with SPK.open(str(path)) as kernel:
    s = kernel[1000000000, 1000000001]
    step = 86400 if full else 21600
    t = np.arange(s.start_second, s.end_second + 1, step)
    x, dx = s.compute_and_differentiate(2451545.0, t / 86400)
    fb = erfa.dtdb(2451545.0, t / 86400, 0, 0, 0, 0)
    rows = np.column_stack((t, x[0], dx[0] / 86400, fb))
    if not full:
        np.savetxt("reference.csv", rows[::8], fmt=["%d", "%.17g", "%.17g", "%.17g"], delimiter=",")
    np.savetxt(sys.stdout, rows, fmt=["%d", "%.17g", "%.17g", "%.17g"], delimiter=",")
