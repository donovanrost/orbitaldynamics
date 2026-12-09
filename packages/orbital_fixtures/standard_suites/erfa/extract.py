"""Extract the supported test vectors from the ERFA 2.0.1 C validation program."""
import hashlib
import json
import re
import sys
from pathlib import Path

SHA = "8a92d0099c48df31ca566bea881c19497dc295dba58dba7136cc2f8443c31f15"
NUMBER = r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?"
MATRIX = "11 12 13 21 22 23 31 32 33"
# Number of input arguments (remaining arguments receive outputs), ordered output labels.
ROUTINES = {
    "gmst82": (2, ""), "gmst06": (4, ""), "gst06a": (4, ""),
    "eo06a": (2, ""), "ee06a": (2, ""), "era00": (2, ""), "sp00": (2, ""),
    "s06": (4, ""), "eors": (2, ""), "xys06a": (2, "x y s"),
    "pmat06": (2, MATRIX), "pnm06a": (2, MATRIX), "pom00": (3, MATRIX),
    "bp06": (2, " ".join("rb" + label for label in MATRIX.split())),
    "pfw06": (2, "gamb phib psib epsa"), "nut06a": (2, "dpsi deps"),
    "bpn2xy": (1, "x y"), "c2ixys": (3, MATRIX), "c2tcio": (3, MATRIX),
    "c2t06a": (6, MATRIX), "hd2ae": (3, "a e"),
    "gc2gd": (2, "e1 p1 h1"), "gc2gde": (3, "e p h"),
    "gd2gc": (4, "1/1 2/1 3/1"), "gd2gce": (5, "1 2 3"),
}
EDGES = {"taitt": "t", "tttai": "a", "taiutc": "u", "utctai": "u",
         "tttcg": "g", "tcgtt": "t", "tdbtcb": "b", "tcbtdb": "b",
         "utcut1": "u", "ut1utc": "u", "taiut1": "u", "ut1tai": "a"}
for name, prefix in EDGES.items():
    ROUTINES[name] = (3 if "ut1" in name else 2, prefix + "2")


def argument(token, body):
    if re.fullmatch(NUMBER, token):
        return float(token)
    if token == "ERFA_WGS84":
        return "WGS84"
    value = re.search(rf"\b{token}\s*=\s*({NUMBER})", body)
    if value:
        return float(value[1])
    array = re.search(rf"\b{token}\[\]\s*=\s*\{{([^}}]+)\}}", body)
    if array:
        return [float(v) for v in array[1].split(",")]
    values = re.findall(rf"\b{token}\[(\d)\]\[(\d)\]\s*=\s*({NUMBER});", body)
    if [(int(i), int(j)) for i, j, _ in values] == [(i, j) for i in range(3) for j in range(3)]:
        return [[float(v) for _, _, v in values[i:i+3]] for i in (0, 3, 6)]
    raise ValueError(f"unsupported input {token}")


def extract(source):
    cases = {}
    for name, (arity, labels) in ROUTINES.items():
        routine = re.search(rf"static void t_{name}\(.*?\n\}}", source, re.S)
        body = routine[0]
        calls = re.findall(rf"\bera{name}\(([^()]*)\)", body, re.I)
        if name in ("gd2gc", "gc2gd"):
            calls = [call for call in calls if "ERFA_WGS84" in call]
        [call] = calls
        inputs = [argument(t.strip(), body) for t in call.split(",")[:arity]]
        expected = []
        for label in labels.split(" "):
            # Match the numerical tail: the actual value can itself be a function call.
            pattern = rf',\s*({NUMBER}),\s*({NUMBER}),\s*"era{name}",\s*"{label}",\s*status\)'
            matches = re.findall(pattern, body, re.I)
            if len(matches) != 1:
                raise ValueError(f"{name}/{label}: expected one assertion, got {len(matches)}")
            value, tolerance = map(float, matches[0])
            row = dict(label=label or "value", expected=value, tolerance=tolerance,
                       upstream_tolerance=tolerance)
            if name in EDGES:
                # Compare fractions of days. Upstream uses split JD; our API rounds
                # both epoch construction and the result to a binary64 second.
                row.update(tolerance=1e-7 / 86400, rationale=(
                    "Single-second epoch ulp is 2.98e-8 s at this date; "
                    "the existing 1e-7 s bound allows input/output rounding."))
            expected.append(row)
        start = source.count("\n", 0, routine.start()) + 1
        cases[name] = dict(inputs=inputs, lines=[start, start + body.count("\n")], checks=expected)
    # Leap-second offsets have three separately dated comparisons.
    dat = re.search(r"static void t_dat\(.*?\n\}", source, re.S)
    for i, args in enumerate(re.findall(r"eraDat\(([^()]+)\)", dat[0]), 1):
        label = f"d{i}"
        [value] = re.findall(rf'vvd\(deltat, ({NUMBER}), 0.0, "eraDat", "{label}"', dat[0])
        cases[f"dat_{i}"] = dict(inputs=list(map(int, args.split(",")[:3])),
                                 lines=[source.count("\n", 0, dat.start()) + 1,
                                        source.count("\n", 0, dat.end()) + 1],
                                 checks=[dict(label=label, expected=float(value),
                                              upstream_tolerance=0.0, tolerance=0.0)])
    if i != 3:
        raise ValueError("expected three eraDat comparisons")
    return cases


if __name__ == "__main__":
    raw = Path(sys.argv[1]).read_bytes()
    if hashlib.sha256(raw).hexdigest() != SHA:
        raise ValueError("upstream SHA-256 mismatch")
    Path(__file__).with_name("cases.json").write_text(
        json.dumps(extract(raw.decode()), indent=2, sort_keys=True) + "\n")
