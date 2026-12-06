#!/usr/bin/env python3 -I
"""G3b: candidate_refresh_spec/source_reports.schema.json is read at compile time by two specs in different packages
(candidate_refresh_spec in orbital_campaign, campaign_repair_spec in orbital_dynamics). Move it to orbital_campaign
priv/ and read it through Application.app_dir/2 (AGENT_GUIDE). Run after move.py; idempotent."""
import os, subprocess
old = "packages/orbital_campaign/lib/orbital_dynamics/contracts/candidate_refresh_spec/source_reports.schema.json"
new = "packages/orbital_campaign/priv/schemas/candidate_refresh_source_reports.schema.json"
if os.path.exists(old):
    os.makedirs(os.path.dirname(new), exist_ok=True)
    subprocess.check_call(["git", "mv", old, new])
p = "packages/orbital_campaign/lib/orbital_dynamics/contracts/candidate_refresh_spec/candidate_refresh_spec.ex"
s = open(p).read()
s = s.replace('Path.join(__DIR__, "source_reports.schema.json")', 'Application.app_dir(:orbital_campaign, "priv/schemas/candidate_refresh_source_reports.schema.json")')
open(p, "w").write(s)
p = "packages/orbital_dynamics/lib/orbital_dynamics/contracts/campaign_repair_spec/campaign_repair_spec.ex"
s = open(p).read()
if "Path.expand(" in s:
    a = s.index("  @source_reports_schema_path Path.expand(")
    b = s.index("  @external_resource @source_reports_schema_path")
    s = s[:a] + '  @source_reports_schema_path Application.app_dir(\n                                :orbital_campaign,\n                                "priv/schemas/candidate_refresh_source_reports.schema.json"\n                              )\n' + s[b:]
    open(p, "w").write(s)
print("run mix format in both packages")
