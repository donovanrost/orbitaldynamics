"""Create the OEM seed from the pinned, independently computed mission states."""
import json
import sys
from datetime import datetime, timedelta
from pathlib import Path

reference, output = map(Path, sys.argv[1:])
states = json.loads(reference.read_text())["samples"]
origin = datetime(2024, 4, 12, 12)
def epoch(row):
    return (origin + timedelta(seconds=row["elapsed_s"])).isoformat()
with output.open("w") as file:
    file.write("CCSDS_OEM_VERS = 3.0\nCREATION_DATE = 2024-04-12T12:00:00\nORIGINATOR = REFERENCE\n")
    file.write("META_START\nOBJECT_NAME = REFERENCE\nOBJECT_ID = 2024-001A\nCENTER_NAME = EARTH\nREF_FRAME = EME2000\nTIME_SYSTEM = UTC\n")
    file.write(f"START_TIME = {epoch(states[0])}\nSTOP_TIME = {epoch(states[-1])}\nMETA_STOP\n")
    for row in states:
        values = [format(x / 1000, ".17g") for vector in row["eme2000"] for x in vector]
        file.write(" ".join([epoch(row), *values]) + "\n")
