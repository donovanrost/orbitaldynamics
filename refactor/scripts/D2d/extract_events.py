"""D2d: analyse the event_risk_indicator clauses (analysis aid for gen_event_risk.py)."""
import re, sys, json
sys.path.insert(0, 'refactor/scripts/D2d')
from oldsrc import read
sys.path.insert(0, "refactor/scripts/D2d")
from extract_replay_risk import split_top

DIR = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner/event_risk_indicator/"
FILES = ["governance_pressure", "timeline_pressure", "operational_feedback", "resource_pressure", "station_downlink_pressure", "review_pressure", "branch_signal"]

def clauses(src):
    starts = [m.start() for m in re.finditer(r"\n  def indicators\(", src)]
    for i, a in enumerate(starts):
        b = starts[i + 1] if i + 1 < len(starts) else len(src)
        yield src[a:b]

def map_body(text, start):
    depth, i = 0, start
    while True:
        c = text[i]
        if c == "{": depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0: return text[start + 1:i]
        i += 1

def analyse():
    out = []
    for f in FILES:
        src = read(DIR + f + ".ex")
        for c in clauses(src):
            head = re.match(r'\n  def indicators\((.*?)(?:\)|\]) do', c, re.S)
            if not head: continue
            h = re.sub(r"\s+", " ", head.group(1))
            m = re.search(r'%\{\n\s*"type" =>', c) or re.search(r'\|> Map\.merge\(%\{\n\s*"type" =>', c)
            if not m:
                out.append(dict(file=f, head=h, none=True)); continue
            st = c.index("%{", m.start())
            body = map_body(c, st + 1)
            take = re.search(r"Map\.take\(PressureRiskFields\.(\w+)\(\)\)", c)
            entries = {}
            for part in split_top(body):
                k, _, v = part.partition("=>")
                entries[k.strip().strip('"')] = re.sub(r"\s+", " ", v.strip())
            pre = c[c.index(" do") + 3: c.index("[")].strip() if "[" in c else ""
            out.append(dict(file=f, head=h, take=take.group(1) if take else None, entries=entries, pre=pre))
    return out

if __name__ == "__main__":
    for r in analyse():
        if r.get("none"): print(r["file"], r["head"], "NO MAP"); continue
        print("=====", r["file"], r["head"][:70], "take=" + str(r["take"]))
        if r["pre"]: print("  PRE:", re.sub(r"\s+", " ", r["pre"])[:200])
        for k, v in r["entries"].items():
            if v != f'event["{k}"]': print("   ", k, "=>", v[:200])
        print("   copies:", len([k for k, v in r["entries"].items() if v == f'event["{k}"]']))
