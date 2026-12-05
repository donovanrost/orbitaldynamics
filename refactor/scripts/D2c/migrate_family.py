"""Migrate one family's provenance stage: register the declaration, drop the legacy wiring.

usage: python3 -I migrate_family.py <family_atom> <ReplaySummary dir/module> [<legacy assembly module> ...]

- adds `family: Families.<Camel>.Provenance` to the registry `@families` (sorted);
- removes the family's entries from the legacy table of `SourceReportSummary.Assembly`;
- points the `ReplaySummary` facade function (when it exists) at the registry;
- `git rm`s the old module tree `candidate_refresh/replay_summary/<dir>{,.ex}`.
"""
import os, re, subprocess, sys

ROOT = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
LIB = f"{ROOT}/packages/orbital_dynamics/lib/orbital_dynamics"
REG = f"{LIB}/campaign_evidence/families/provenance.ex"
ASM = f"{LIB}/candidate_refresh/source_report_summary/assembly.ex"
FAC = f"{LIB}/candidate_refresh/replay_summary.ex"


def camel(s):
    return "".join(p.capitalize() for p in s.split("_"))


def main(family, old, *asm):
    mod = f"OrbitalDynamics.CampaignEvidence.Families.{camel(family)}.Provenance"
    s = open(REG).read()
    if f"    {family}:" not in s:
        m = re.search(r"  @families %\{\n(.*?)\n  \}", s, re.S)
        entries = re.findall(r"    (\w+):\n?\s*([\w.]+)", m.group(1))
        entries.append((family, mod))
        entries.sort()
        body = ",\n".join(f"    {k}: {v}" for k, v in entries)
        s = s[: m.start(1)] + body + s[m.end(1):]
        open(REG, "w").write(s)
    a = open(ASM).read()
    for seg in asm:
        # entries may span lines once formatted: an entry runs up to the next `fn`/`&` or the `]`
        a = re.sub(
            r"\n      fn (?:(?!\n      (?:fn|&)).)*?ReplaySummary\." + re.escape(seg) + r"\.(?:(?!\n      (?:fn|&)).)*?(?=\n      (?:fn|&)|\n    \])",
            "",
            a,
            flags=re.S,
        )
    open(ASM, "w").write(a)
    f = open(FAC).read()
    f = re.sub(
        r"(  def %s\(refresh_or_artifact\) do\n)(.*?)(\n  end)" % family,
        lambda m: m.group(1) + f"    Provenance.replay(:{family}, refresh_or_artifact)" + m.group(3),
        f,
        flags=re.S,
    )
    open(FAC, "w").write(f)
    path = f"{LIB}/candidate_refresh/replay_summary/{old}"
    for target in (path, path + ".ex"):
        if os.path.exists(target):
            subprocess.check_call(["git", "rm", "-rq", target], cwd=ROOT)


main(*sys.argv[1:])
