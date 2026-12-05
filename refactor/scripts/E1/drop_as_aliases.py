#!/usr/bin/env python3 -I
"""E1 step 3: drop `, as: Old` aliases left by orbital.rename and use the new short names."""
import re, subprocess
import glob
files = [f for pat in ("packages/**/*.ex", "packages/**/*.exs", "apps/**/*.ex", "apps/**/*.exs") for f in glob.glob(pat, recursive=True) if "/_build/" not in f and "/deps/" not in f]
PAIRS = [("SourceBoundProvider", "CampaignEnvironmentProvider"), ("CachedEnvironment", "CampaignEnvironment")]
for f in files:
    if not f.endswith((".ex", ".exs")):
        continue
    s = o = open(f).read()
    for new, old in PAIRS:
        a = "alias OrbitalDynamics.Environment.%s, as: %s" % (new, old)
        if a in s:
            s = s.replace(a, "alias OrbitalDynamics.Environment.%s" % new)
            s = re.sub(r"(?<![\w.])%s\b" % old, new, s)
    if s != o:
        open(f, "w").write(s); print(f)
