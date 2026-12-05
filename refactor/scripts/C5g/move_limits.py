#!/usr/bin/env python3 -I
"""C5g: move the operational-readiness model-limit functions from OperationalReadinessValidation
into OperationalReadinessCapabilityContext (specs reference them as limit sources)."""
import re, glob
C = "packages/orbital_dynamics/lib/orbital_dynamics/contracts/"
v = open(C + "operational_readiness_validation.ex").read()
ctx = open(C + "operational_readiness_capability_context.ex").read()
pat = re.compile(r"  def (\w+_model_limits) do\n(?:    .*\n)+?  end\n\n")
found = pat.findall(v)
blocks = [m.group(0) for m in pat.finditer(v)]
names = [m.group(1) for m in pat.finditer(v)]
assert len(names) == 10, names
# operational_readiness_model_limits already lives in the context (validation delegates)
moved = [(n, b) for n, b in zip(names, blocks) if n != "operational_readiness_model_limits"]
for n, b in zip(names, blocks): v = v.replace(b, "")
for n, _ in moved:
    v = re.sub(r"(?<![.\w])%s\(\)" % n, "OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.%s()" % n, v)
v = re.sub(r"(?<![.\w])operational_readiness_model_limits\(\)", "OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.operational_readiness_model_limits()", v)
add = "".join(b.rstrip("\n") + "\n\n" for _, b in moved)
ctx = ctx.rstrip()[:-3].rstrip() + "\n\n" + add.rstrip("\n") + "\nend\n"
open(C + "operational_readiness_capability_context.ex", "w").write(ctx)
open(C + "operational_readiness_validation.ex", "w").write(v)
# external callers
for p in glob.glob("packages/*/lib/**/*.ex", recursive=True) + glob.glob("packages/*/test/**/*.exs", recursive=True):
    t = open(p).read(); o = t
    for n in names:
        t = t.replace("OperationalReadinessValidation.%s" % n, "OperationalReadinessCapabilityContext.%s" % n)
    if t != o:
        if "OperationalReadinessCapabilityContext" in t and "alias OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext" not in t and "OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext" not in o:
            print("needs alias:", p)
        open(p, "w").write(t); print("rewrote", p)
