"""Move a family's summary reader modules into families/<family>/summary/.

Usage: move_hooks.py FAMILY_DIR OLD_MODULE_SUFFIX:NEW_FILE:NEW_MODULE_SUFFIX ...

OLD_MODULE_SUFFIX is relative to OrbitalDynamics.CandidateRefresh.SourceReportSummary and
names a file under candidate_refresh/source_report_summary/ (snake_cased path); NEW_FILE is
relative to families/<FAMILY_DIR>/ and NEW_MODULE_SUFFIX relative to
OrbitalDynamics.CampaignEvidence.Families.  `git mv`s the file and rewrites every reference
in lib/ and test/ (module name and `alias ... as:` forms stay valid because the last
segment is kept by the caller).
"""
import os, re, subprocess, sys

ROOT = "packages/orbital_dynamics"
OLD_NS = "OrbitalDynamics.CandidateRefresh.SourceReportSummary"
NEW_NS = "OrbitalDynamics.CampaignEvidence.Families"
OLD_DIR = f"{ROOT}/lib/orbital_dynamics/candidate_refresh/source_report_summary"
NEW_DIR = f"{ROOT}/lib/orbital_dynamics/campaign_evidence/families"

def snake(s):
    return re.sub(r"(?<!^)(?=[A-Z])", "_", s).lower()

def main(family, *specs):
    renames = {}
    for spec in specs:
        old_suffix, new_file, new_suffix = spec.split(":")
        old_file = "/".join(snake(p) for p in old_suffix.split(".")) + ".ex"
        src = f"{OLD_DIR}/{old_file}"
        dst = f"{NEW_DIR}/{family}/{new_file}"
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        subprocess.check_call(["git", "mv", src, dst])
        renames[f"{OLD_NS}.{old_suffix}"] = f"{NEW_NS}.{new_suffix}"
    files = subprocess.check_output(
        ["grep", "-rlE", "|".join(re.escape(k) for k in renames), ROOT + "/lib", ROOT + "/test"],
        text=True).split() if renames else []
    # longest names first so a prefix never shadows a longer module
    ordered = sorted(renames.items(), key=lambda kv: -len(kv[0]))
    for path in files:
        s = open(path).read()
        o = s
        for old, new in ordered:
            s = re.sub(re.escape(old) + r"(?![A-Za-z0-9_])", new, s)
        if s != o:
            open(path, "w").write(s)

main(*sys.argv[1:])
