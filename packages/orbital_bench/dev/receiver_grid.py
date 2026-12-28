"""Print deterministic jobs for the offline receiver scorer. v in cm/s, f in tenths."""
from itertools import product
from sys import argv

mandatory = [(p, v, 0, 0, 0) for p, v in product((5, 2), (5, 2))]
mandatory += [(p, p, f, t, 0) for p, f, t in product((5, 2), (5, 9), (60, 300, 900))]
velocities = (1, 2, 3, 4, 5, 6, 8, 10, 15, 20, 30, 50)
positions = (2, 5, 10, 20, 50)
profiles = [(0, 0), (9, 900)]
cells = mandatory + [(5, 5, 9, 3600, 0), (10, 8, 5, 300, 0)]
for f, t in profiles:
    cells.extend((5, v, f, t, 0) for v in velocities)
    cells.extend((p, 5, f, t, 0) for p in positions)
    cells.extend((5, 5, f, t, d) for d in (2, 10))

if __name__ == "__main__":
    if argv[1:] == ["mandatory"]:
        cells = mandatory
    elif len(argv) > 1:
        cells = [(5, int(argv[1]), f, t, 0) for f, t in profiles]
    for cell, i, model in product(dict.fromkeys(cells), range(4), "WOGM"):
        if model != "M" or cell[2]:  # Matched white is W by construction.
            print(model, i, *cell)
