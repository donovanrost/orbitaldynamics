"""Turn an old replay-summary module (read from git) into the body of a provenance hook module.

usage: python3 -I to_hook.py <old path relative to the repo root> <new Module name> <out path>

It drops the helpers every old module repeated (`summary_integer`, `source_report_summary_contract`,
`compact_map`), points `summary_integer/2` at `Orbital.Lineage.Project.integer/2` and renames the
module. The header of the old `summary/3` (model, source, contract, counts, paths, trust boundaries,
assumptions) is then removed by hand: the engine builds it.
"""
import re, subprocess, sys

old, module, out = sys.argv[1:4]
root = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
src = subprocess.check_output(["git", "show", f"HEAD:{old}"], cwd=root, text=True)
src = re.sub(r"defmodule \S+ do", f"defmodule {module} do", src, count=1)
src = src.replace("@moduledoc false", '@moduledoc """\n  The provenance stage of the family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).\n  """', 1)
for name in ["summary_integer", "source_report_summary_contract", "compact_map"]:
    src = re.sub(r"\n  defp %s\(.*?(?=\n  defp? |\n  @doc|\nend)" % name, "", src, flags=re.S)
src = src.replace("summary_integer(", "Project.integer(")
open(out, "w").write(src)

# Drop the header map entries the engine builds (best effort; check the result).
src = open(out).read()
src = re.sub(r'\n      "(model|source|source_report_count|source_report_row_count|source_report_paths|trust_boundary_status|trust_boundaries)" =>[^\n]*', "", src)
src = re.sub(r'\n      "contract" =>(?:\s*\n\s*)?\s*source_report_summary_contract\([^)]*\),?', "", src)
src = re.sub(r',?\n      "assumptions" => %\{.*?\n      \}', "", src, flags=re.S)
open(out, "w").write(src)
