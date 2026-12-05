"""D3c3: drop RowSupport imports a module no longer uses after its row literal became a spec."""
import glob, re, sys
for f in glob.glob("packages/orbital_dynamics/lib/orbital_dynamics/operator_review/*.ex"):
    s = open(f).read()
    m = re.search(r"  import OrbitalDynamics\.OperatorReview\.RowSupport,\s*only: \[(.*?)\]\n", s, re.S)
    if not m: continue
    body = s[:m.start()] + s[m.end():]
    items = [i.strip() for i in m.group(1).split(",") if i.strip()]
    keep = [i for i in items if re.search(r"(?<![\w.:])%s\(|&%s/" % ((i.split(":")[0],) * 2), body)]
    if keep == items: continue
    new = ("  import OrbitalDynamics.OperatorReview.RowSupport, only: [%s]\n" % ", ".join(keep)) if keep else ""
    open(f, "w").write(s[:m.start()] + new + s[m.end():])
    print("pruned", f.split("/")[-1], set(items) - set(keep))
