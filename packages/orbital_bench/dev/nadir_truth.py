"""Regenerate the simulator-only J2 truth from the navigation crate."""
from pathlib import Path
from struct import pack
from sys import path

path.insert(0, str(Path("dev").resolve()))
from taylor import advance, arc, derivatives

target = Path("../../packages/orbital_bench/native/observation/fixtures/nadir_truth.bin")
with target.open("wb") as out:
    state = arc[0]
    for _ in range(371):
        out.write(pack("<12d", *state, *derivatives(state)))
        state = advance(state, seconds=1)
