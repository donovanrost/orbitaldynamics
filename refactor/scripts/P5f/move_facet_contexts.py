#!/usr/bin/env python3 -I
"""P5f: move the four facet context builders into Timeline.Normalize (they only serve the timeline
normalizer and called its policies; the Facet <-> Timeline namespace cycle is gone)."""
import subprocess, re, glob
names = {"throughput_context": "ThroughputContext", "execution_uncertainty_context": "ExecutionUncertaintyContext",
         "command_window_context": "CommandWindowContext", "station_calendar_context": "StationCalendarContext"}
base = "packages/orbital_activity/lib/orbital/activity/"
for f, mod in names.items():
    subprocess.check_call(["git", "mv", base + "facet/%s.ex" % f, base + "timeline/normalize/%s.ex" % f])
files = glob.glob("packages/orbital_activity/**/*.ex*", recursive=True) + ["refactor/renames/orbital_activity.exs"]
for p in files:
    s = open(p).read(); o = s
    for mod in names.values():
        s = s.replace("Orbital.Activity.Facet.%s" % mod, "Orbital.Activity.Timeline.Normalize.%s" % mod)
    if s != o: open(p, "w").write(s); print(p)
