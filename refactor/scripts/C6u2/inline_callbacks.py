#!/usr/bin/env python3 -I
"""C6u2: replace the callback-keyword-list injection of the campaign hub chain by direct calls.

Reads the callback tables of `CampaignArtifactValidation` (from git HEAD~ state, i.e. the
commit before this node) and rewrites `call(callbacks, :name, [args])` / `callback(callbacks, :name)`
in the given contract modules. Statements whose name is in DROP are removed (the spec now declares
the field as `contract/1`). Run from the repo root; the modules are `git mv`ed beforehand.
"""
import re, subprocess, sys

HUB = "packages/orbital_dynamics/lib/orbital_dynamics/contracts/campaign_artifact_validation.ex"
BASE = sys.argv[1]  # git ref holding the hub, e.g. decomp/integration
hub = subprocess.check_output(["git", "show", f"{BASE}:{HUB}"], text=True)

def table(name):
    m = re.search(r"defp %s do\n    \[(.*?)\n    \]\n  end" % name, hub, re.S)
    out = {}
    for k, v in re.findall(r"(\w+):\s*(&[\w.]+/\d+)", m.group(1)):
        out[k] = v
    return out

PLAN, REPAIR = table("plan_callbacks"), table("repair_callbacks")

DROP = {
    "validate_optional_contact_filter_report", "validate_optional_resource_filter_report",
    "validate_optional_resource_filter_summary", "validate_optional_resource_projection_report",
    "validate_optional_resource_projection_flow_summary", "validate_optional_operator_review_package",
    "validate_optional_scheduler_handoff_manifest", "validate_optional_command_window_report",
    "validate_optional_operational_timeline_report",
}

def match_close(s, i, open_c, close_c):
    depth = 0
    j = i
    while True:
        c = s[j]
        if c == '"':
            j = s.index('"', j + 1)
            while s[j - 1] == "\\": j = s.index('"', j + 1)
        elif c == open_c: depth += 1
        elif c == close_c:
            depth -= 1
            if depth == 0: return j
        j += 1

def fn(expr): return expr[1:].rsplit("/", 1)[0]

def rewrite(s, tbl, drop=DROP):
    pat = re.compile(r"\|>\s*call\(\s*callbacks,\s*:(\w+),\s*\[")
    while True:
        m = pat.search(s)
        if not m: break
        name = m.group(1)
        lb = m.end() - 1
        rb = match_close(s, lb, "[", "]")
        rp = s.index(")", rb)
        args = s[lb + 1:rb]
        s = s[:m.start()] + ("" if name in drop else "|> %s(%s)" % (fn(tbl[name]), args)) + s[rp + 1:]
    pat2 = re.compile(r"call\(\s*(\w+),\s*callbacks,\s*:(\w+),\s*\[")
    while True:
        m = pat2.search(s)
        if not m: break
        lb = m.end() - 1
        rb = match_close(s, lb, "[", "]")
        rp = s.index(")", rb)
        s = s[:m.start()] + "%s(%s, %s)" % (fn(tbl[m.group(2)]), m.group(1), s[lb + 1:rb]) + s[rp + 1:]
    s = re.sub(r"callback\(callbacks, :(\w+)\)", lambda m: tbl[m.group(1)], s)
    return s

if __name__ == "__main__":
    path, which = sys.argv[2], sys.argv[3]
    s = open(path).read()
    s = rewrite(s, {"repair": REPAIR, "plan": PLAN}[which])
    open(path, "w").write(s)
