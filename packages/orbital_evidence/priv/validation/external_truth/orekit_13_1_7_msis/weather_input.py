"""Encode a caller-supplied CelesTrak CSV for Orekit's fixed-width-only loader."""
import csv
import sys
from datetime import date, timedelta
from pathlib import Path

source, start, directory = sys.argv[1:4]
all_rows = "--all" in sys.argv[4:]
start = date.fromisoformat(start)
directory = Path(directory)
with open(source) as stream:
    rows = [row for row in csv.DictReader(stream)
            if start - timedelta(days=5) <= date.fromisoformat(row["DATE"]) <= start + timedelta(days=4)]
if all_rows:
    with open(source) as stream:
        rows = list(csv.DictReader(stream))
elif len(rows) != 10:
    raise ValueError("arc needs ten consecutive daily rows")
lines = []
audit = []
for row in rows:
    flag = row["F10.7_DATA_TYPE"]
    if flag == "PRD" and "BEGIN DAILY_PREDICTED" not in lines:
        lines.append("BEGIN DAILY_PREDICTED")
    if flag == "PRM" and "BEGIN MONTHLY_FIT" not in lines:
        lines.append("BEGIN MONTHLY_FIT")
    if not all_rows and flag not in ("OBS", "INT"):
        raise ValueError("observed arc input required")
    line = list(" " * 130)
    def put(offset, width, text):
        if len(text) > width:
            raise ValueError(f"{row['DATE']} field overflow at {offset}")
        line[offset:offset + width] = text.rjust(width)
    put(0, 10, row["DATE"].replace("-", " "))
    for i in range(8):
        put(19 + 3*i, 2, row[f"KP{i+1}"])
        put(47 + 4*i, 3, row[f"AP{i+1}"])
    put(43, 3, row["KP_SUM"])
    put(79, 3, row["AP_AVG"])
    put(99, 1, str(["OBS", "INT", "PRD", "PRM"].index(row["F10.7_DATA_TYPE"])))
    for offset, key in [(93,"F10.7_ADJ"), (101,"F10.7_ADJ_CENTER81"), (107,"F10.7_ADJ_LAST81"),
                        (113,"F10.7_OBS"), (119,"F10.7_OBS_CENTER81"), (125,"F10.7_OBS_LAST81")]:
        put(offset, 5, f"{float(row[key]):.1f}")
    lines.append("".join(line))
    audit.append(",".join(row[k] for k in ["DATE","F10.7_OBS","F10.7_OBS_CENTER81","AP_AVG",
                                           *(f"AP{i+1}" for i in range(8))]))
(directory/"weather.txt").write_text("\n".join(lines+[key for key in ("BEGIN DAILY_PREDICTED","BEGIN MONTHLY_FIT") if key not in lines])+"\n")
(directory/"audit.csv").write_text("\n".join(audit)+"\n")
