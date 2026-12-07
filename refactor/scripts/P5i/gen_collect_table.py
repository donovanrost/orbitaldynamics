"""One-shot (P5i): fold the Families.<Family>.Collect modules that hold only `declaration/0`
into clauses of one module. Usage: gen_collect_table.py FAMILIES_DIR OUT_FILE LIST_FILE
(LIST_FILE: the converted paths, one per line, written to stdout-side by the caller)."""
import re, sys, glob
fam_dir, out = sys.argv[1], sys.argv[2]
conv, aliases, clauses = [], set(), []
for f in sorted(glob.glob(fam_dir + "/*/collect.ex")):
    s = open(f).read()
    defs = re.findall(r"^  (?:def|defp|defmacro) ", s, re.M)
    attrs = [a for a in re.findall(r"^  @(\w+)", s, re.M) if a not in ("moduledoc", "doc")]
    if len(defs) != 1 or attrs:
        continue
    fam = f.split("/")[-2]
    doc = re.search(r'@moduledoc """\n(.*?)\n  """', s, re.S).group(1)
    doc = " ".join(l.strip() for l in doc.splitlines())
    for a in re.findall(r"^  (alias [^\n]*(?:,\n    [^\n]*)?)\n", s, re.M):
        aliases.add(a)
    start = s.index("  def declaration")
    body = s[start:].rstrip()
    assert body.endswith("\nend")
    body = body[:-4].rstrip()
    body = re.sub(r"def declaration\b", "def declaration(:%s)" % fam, body, count=1)
    clauses.append("  # %s: %s\n%s" % (fam, doc, body))
    conv.append(f)
alias_lines = sorted(aliases)
open(out, "w").write('''defmodule Orbital.CampaignEvidence.Families.Collect.Declarations do
  @moduledoc """
  The collect declarations of the families that need nothing but a declaration (see
  `Orbital.CampaignEvidence.Families.Collect` for the format and the registry). Families with
  helper functions of their own keep a `Families.<Family>.Collect` module.
  """

%s

  @doc "The collect declaration of `family`."
  @spec declaration(atom()) :: map()
%s

  @doc "The families declared here."
  @spec families() :: [atom()]
  def families, do: %s
end
''' % ("\n".join(alias_lines), "\n\n".join(clauses), "[" + ", ".join(":" + f.split("/")[-2] for f in conv) + "]"))
open(sys.argv[3], "w").write("\n".join(conv))
print(len(conv))
