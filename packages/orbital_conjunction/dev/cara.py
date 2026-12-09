"""Extract offline comparison inputs from a local NASA CARA Analysis Tools checkout."""
import csv
import gzip
import hashlib
import json
import re
import shutil
import sys
from pathlib import Path

import openpyxl  # 3.1.5
import xlrd  # 2.0.2

root = Path(sys.argv[1])
out = Path(__file__).resolve().parents[1] / "test/fixtures/cara"
out.mkdir(parents=True, exist_ok=True)
hashes = {}


def source(relative):
    p = root / relative
    hashes[str(relative)] = hashlib.sha256(p.read_bytes()).hexdigest()
    return p


def save(name, data):
    (out / name).write_text(json.dumps(data, sort_keys=True, indent=2, allow_nan=False) + "\n")


cdms = Path("DataFiles/PcTestCaseCDMs")
sheet = openpyxl.load_workbook(source(cdms / "CARA_PcMethod_Test_Conjunctions.xlsx"),
                               read_only=True, data_only=True).active.values
headers = next(sheet)
cases = []
messages = {}
for values in sheet:
    row = dict(zip(headers, values))
    key = row["Conjunction_ID"]
    if not key:
        continue
    cases.append(dict(id=key, radius_km=row["HBR_m"] / 1000, probability=row["Pc2D"]))
    message = source(cdms / (key + ".cdm")).read_bytes().decode("ascii")
    if key == "000030580_conj_000019175_20230302_224136_20230224_154111":
        # Optional drag parameter violates the wire range and is unused by Pc.
        message, n = re.subn(r"(?m)^CD_AREA_OVER_MASS + = -0\.048677 \[m\*\*2/kg\]\r?\n", "", message)
        assert n == 1
        message, n = re.subn(r"(?m)^SEDR += -0\.000001 \[W/kg\]\r?\n", "", message)
        assert n == 1
    messages[key] = message
assert len(cases) == 53
save("cdms.json", cases)
(out / "messages.json.gz").write_bytes(gzip.compress(json.dumps(messages, sort_keys=True).encode(), mtime=0))

pc = Path("DistributedMatlab/ProbabilityOfCollision")
reference = source(pc / "Pc3D_Hall_Utils/Output_AlfanoTestCases_Pc3D/A09TestCases_01_12_Distributed.csv")
cases = []
for row in csv.DictReader(reference.open()):
    n = int(row["Case"])
    path = Path("DataFiles/AlfanoInputData/Alfano_2009_Test_Cases") / f"Case{n} data at TCA.xls"
    table = xlrd.open_workbook(str(source(path))).sheet_by_index(0)

    def vector(i, scale):
        return [table.cell_value(i, j) / scale for j in range(3)]

    def obj(i):
        return dict(position=vector(i, 1000), velocity=vector(i + 4, 1000),
                    covariance=[vector(j, 1e6) for j in range(i + 8, i + 11)])

    cases.append(dict(id=n, radius_km=float(row["HBR"])/1000,
                      probability=None if row["CARA_Pc2D"] == "NaN" else float(row["CARA_Pc2D"]),
                      primary=obj(4), secondary=obj(22)))
save("alfano.json", cases)

# Extract the published unit-test literals, without executing MATLAB code.
matlab = source(pc / "UnitTests/PcCircle_UnitTest.m").read_text()


def literal(section, name):
    match = re.search(r"\b" + name + r"\s*=\s*\{?\[([^\]]+)\]", section)
    return [float(n) for n in re.findall(r"[-+]?(?:\d+(?:\.\d*)?|\.\d+)(?:[Ee][-+]?\d+)?", match[1])]


def unit_case(section, prefix, scale, radii, probabilities):
    def obj(i):
        cov = literal(section, prefix + ("Cov" if prefix else "c") + i)
        # Roundoff-level asymmetry in the printed matrices. Use lower triangle.
        return dict(position=[v/scale for v in literal(section, prefix + ("R" if prefix else "r") + i)],
                    velocity=[v/scale for v in literal(section, prefix + ("V" if prefix else "v") + i)],
                    covariance=[[cov[3*max(a,b)+min(a,b)]/scale**2 for b in range(3)] for a in range(3)])
    return dict(primary=obj("1"), secondary=obj("2"), radii_km=[r/scale for r in radii], probabilities=probabilities)


sweep = matlab.split("function testMultipleElements")[1]
npd = matlab.split("function testNPDCovariance")[1].split("function ")[0]
npd = re.sub(r'\bcov([12])\b', r'c\1', npd)
save("omitron.json", [
    unit_case(matlab, "omitron", 1, [0.020], [2.706023476569787e-05]),
    unit_case(sweep, "", 1000, literal(sweep, "HBR"), literal(sweep, "expSolution")[:-1]),
    unit_case(npd, "", 1000, [52.84], [0]),
])
duration = source(pc / "Utils/UnitTests/LinearConjDuration_UnitTest.m").read_text()
bounds = []
for section in duration.split("function test")[1:]:
    def scalar(name):
        return float(re.search(r"\b" + name + r"\s*=\s*([^;]+);", section)[1])
    case = unit_case(section, "", 1000, [scalar("HBR")], [])
    case["bounds_s"] = [scalar("exptau0"), scalar("exptau1")]
    bounds.append(case)
save("duration.json", bounds)
for license_file in [root / "NOSA_GSC-18593-1.pdf", root / "NOSA_GSC-19374-1.pdf"]:
    shutil.copyfile(source(license_file.name), out / license_file.name)
save("sha256.json", hashes)
