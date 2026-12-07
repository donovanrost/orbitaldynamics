"""One-shot (P5i): fold the data-only Families.<Family>.Risk modules into one table module.

Usage: gen_risk_table.py FAMILIES_DIR OUT_FILE   (also `git rm`s nothing; the caller does).
Modules with helper functions or extra attributes are kept and listed on stdout as `keep`."""
import re, sys, os, glob
fam_dir, out = sys.argv[1], sys.argv[2]
entries, converted = [], []
for path in sorted(glob.glob(os.path.join(fam_dir, "*/risk.ex"))):
    fam = path.split("/")[-2]
    s = open(path).read()
    if re.search(r"^  defp|^  @source", s, re.M):
        print("keep", fam); continue
    m = re.search(r"  @copied (~w\(.*?\n  \)|~w\(.*?\))\n", s, re.S)
    body = re.search(r"  def declaration do\n(.*?)\n  end\n", s, re.S).group(1)
    if m:
        words = m.group(1)[3:-1].split()
        lines, cur = [], ""
        for w in words:
            if len(cur) + len(w) + 1 > 80:
                lines.append(cur); cur = ""
            cur = (cur + " " + w).strip()
        lines.append(cur)
        sigil = "~w(\n" + "\n".join("      " + l for l in lines) + "\n    )"
        body = body.replace("@copied", sigil)
    elif "@copied" in body:
        raise SystemExit("copied missing " + fam)
    entries.append("    %s:\n%s" % (fam, body.strip("\n")))
    converted.append(fam)
tpl = '''defmodule %s do
  @moduledoc """
  %s
  """

  @declarations [
%s
  ]

  @doc "The `{family, declaration}` pairs."
  @spec table() :: [{atom(), map()}]
  def table, do: @declarations
end
'''
tl = [(f, e) for f, e in zip(converted, entries) if f.startswith("timeline_")]
ot = [(f, e) for f, e in zip(converted, entries) if not f.startswith("timeline_")]
base = "Orbital.ReplanningEvidence.Families.Risk.Declarations"
open(out, "w").write(tpl % (base,
  "The risk declarations of the non-timeline families whose rows are pure data (see\n  `Orbital.Lineage.Risk`), as one table keyed by family. Families whose rows derive values with\n  functions keep their own `Families.<Family>.Risk` module; the timeline families are in\n  `Risk.Declarations.Timeline`. `Orbital.ReplanningEvidence.Families.Risk` reads them all.",
  ",\n".join(e for _, e in ot)))
open(out.replace(".ex", "_timeline.ex"), "w").write(tpl % (base + ".Timeline",
  "The risk declarations of the timeline families whose rows are pure data (see\n  `Orbital.ReplanningEvidence.Families.Risk.Declarations`).",
  ",\n".join(e for _, e in tl)))
print("converted", len(converted), " ".join(converted))
