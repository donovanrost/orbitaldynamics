"""Offline fixture oracle for the coordination profile, Release 2.1 Tables 1–2."""
import csv
import json
import re
from decimal import Decimal
from pathlib import Path
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[1] / "test/fixtures/coordination"
HEADER = "CLASSIFICATION CREATION_DATE ORIGINATOR MESSAGE_FOR MESSAGE_ID".split()
META = """OBJECT OBJECT_DESIGNATOR CATALOG_NAME OBJECT_NAME INTERNATIONAL_DESIGNATOR
OBJECT_TYPE OPS_STATUS OPERATOR_ORGANIZATION OPERATOR_PHONE OPERATOR_EMAIL
EPHEMERIS_NAME COVARIANCE_METHOD MANEUVERABLE ORBIT_CENTER REF_FRAME GRAVITY_MODEL
ATMOSPHERIC_MODEL N_BODY_PERTURBATIONS SOLAR_RAD_PRESSURE EARTH_TIDES INTRACK_THRUST""".split()
OD = """TIME_LASTOB_START TIME_LASTOB_END RECOMMENDED_OD_SPAN ACTUAL_OD_SPAN
OBS_AVAILABLE OBS_USED TRACKS_AVAILABLE TRACKS_USED RESIDUALS_ACCEPTED WEIGHTED_RMS""".split()
PHYSICAL = """AREA_PC MASS HBR CD_AREA_OVER_MASS CR_AREA_OVER_MASS THRUST_ACCELERATION
SEDR APOAPSIS_ALTITUDE PERIAPSIS_ALTITUDE INCLINATION""".split()
STATE = "X Y Z X_DOT Y_DOT Z_DOT".split()
AXES = "R T N RDOT TDOT NDOT".split()
COV = [f"C{i}_{j}" for n, i in enumerate(AXES) for j in AXES[:n+1]]
TEXT = """CONJUNCTION_ID TCA START_SCREEN_PERIOD STOP_SCREEN_PERIOD SCREEN_VOLUME_FRAME
SCREEN_VOLUME_SHAPE COLLISION_PROBABILITY_METHOD COLLISION_MAX_PC_METHOD""".split()


def normalize(fields):
    fields = {k: v for k, v in fields.items() if v and not k.endswith("_UNIT")}
    header = {k.lower(): fields.pop(k) for k in HEADER}
    header["version"] = fields.pop("TRACSS_CDM_VERS")
    objects = []
    for prefix in ("SAT1_", "SAT2_"):
        obj = {k[5:]: fields.pop(k) for k in list(fields) if k.startswith(prefix)}
        meta = {k: obj.pop(k) for k in META if k in obj}
        meta["OBJECT"] = meta["OBJECT"].replace(" ", "")
        if meta["MANEUVERABLE"] == "N/A":
            meta["MANEUVERABLE"] = "UNKNOWN"
        od = {}
        for key in OD:
            value = obj.pop(key)
            if key.startswith(("OBS_", "TRACKS_")):
                value = int(value)
            elif not key.startswith("TIME_"):
                value = float(value)
            od[key] = value
        physical = {k: float(obj.pop(k)) for k in PHYSICAL if k in obj}
        state = [float(obj.pop(k)) for k in STATE]
        cov = [float(obj.pop(k)) for k in COV]
        for key in list(obj):
            if key.startswith("DCP_"):
                obj[key] = list(map(float, obj[key].split()))
            elif key == "DENSITY_FORECAST_UNCERTAINTY":
                obj[key] = float(obj[key])
        comments = {"state": [obj.pop("COMMENT")]} if "COMMENT" in obj else {}
        objects.append(dict(comments=comments, metadata=meta, od=od, additional=physical, state=state,
                            covariance=cov, covariance_metadata=obj))
    user = [[k[13:], fields.pop(k)] for k in list(fields) if k.startswith("USER_DEFINED_")]
    relative = {k: v if k in TEXT else float(v) for k, v in fields.items()}
    for axis in "XYZ":
        key = "SCREEN_VOLUME_" + axis
        relative[key] = float(Decimal(fields[key]) * 1000)
    return dict(header=header, relative=relative, objects=objects, user_defined=user)


def xml():
    root = ET.parse(ROOT / "example.xml").getroot()
    fields = {"TRACSS_CDM_VERS": root.attrib["version"]}
    for n, seg in enumerate(root.findall("body/segment"), 1):
        for leaf in seg.iter():
            if not len(leaf) and not leaf.tag.startswith("USER_DEFINED_"):
                fields[f"SAT{n}_{leaf.tag}"] = leaf.text
    for section in ("header", "body/relativeMetadataData", ".//userDefinedParameters"):
        for leaf in root.find(section).iter():
            if not len(leaf):
                value = leaf.text
                if leaf.tag in ("SCREEN_VOLUME_X", "SCREEN_VOLUME_Y", "SCREEN_VOLUME_Z"):
                    assert leaf.attrib["units"] == "m"
                    value = str(Decimal(value) / 1000)
                fields[leaf.tag] = value
    return normalize(fields)


def kvn():
    fields = {}
    prefix = ""
    for line in (ROOT / "derived.kvn").read_text().splitlines():
        key, value = line.split(" = ")
        value = re.sub(r" \[.*\]$", "", value)
        if key == "OBJECT":
            prefix = f"SAT{value[-1]}_"
        if key.startswith("USER_DEFINED_"):
            prefix = ""
        fields[prefix + key.replace("CCSDS_CDM_VERS", "TRACSS_CDM_VERS")] = value
    return normalize(fields)


def example(name):
    return json.loads((ROOT / f"{name}.json").read_text())["tracssCdms"][0]


fixed = example("fixed")
with (ROOT / "derived.csv").open("w", newline="") as output:
    writer = csv.DictWriter(output, fieldnames=fixed, lineterminator="\n")
    writer.writeheader()
    writer.writerow(fixed)
with (ROOT / "derived.kvn").open("w") as output:
    for key, value in fixed.items():
        if not value or key.endswith("_UNIT"):
            continue
        name = re.sub("^SAT[12]_", "", key).replace("TRACSS_CDM_VERS", "CCSDS_CDM_VERS")
        unit = fixed.get(key + "_UNIT")
        if name in ("MAHALANOBIS_DISTANCE", "APPROACH_ANGLE", "MASS", "HBR"):
            unit = None
        if name in ("SCREEN_VOLUME_X", "SCREEN_VOLUME_Y", "SCREEN_VOLUME_Z"):
            unit = "km"
        if name == "RESIDUALS_ACCEPTED":
            unit = "%"
        if name == "DCP_SENSITIVITY_VECTOR_VELOCITY":
            unit = "m/sec"
        print(f"{name} = {value}" + (f" [{unit}]" if unit else ""), file=output)
model = normalize(fixed)
with (ROOT / "derived.csv").open() as source:
    assert normalize(next(csv.DictReader(source))) == kvn() == model
inertial = normalize(example("inertial"))
for obj in inertial["objects"]:
    assert obj["metadata"]["REF_FRAME"] == "EME2000"
    obj["metadata"]["REF_FRAME"] = "ITRF"
assert inertial == model
for name, result in (("fixed", model), ("xml", xml())):
    (ROOT / f"{name}.expected.json").write_text(json.dumps(result, indent=2) + "\n")
