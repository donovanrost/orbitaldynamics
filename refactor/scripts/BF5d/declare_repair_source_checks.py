#!/usr/bin/env python3
"""BF5d: turn the repetitive steps of CampaignRepairSpec.Checks.validate/2 into a declared table.

Three step shapes are regular and become entries of `@declared_checks`:
  |> Mod.validate(artifact)                          -> {:artifact, Mod}
  |> Mod.fun("$.f", Map.get(artifact, "f"))          -> {:field, "f", Mod, :fun}
  |> Mod.fun(Map.get(artifact, "f"))                 -> {:value, "f", Mod, :fun}
Every other step stays in the pipeline. Issue order never matters (the validation envelope sorts)."""
import re
F = "packages/orbital_replanning/lib/orbital/replanning/contracts/campaign_repair_spec/checks.ex"
s = open(F).read()
a = s.index("  def validate(issues, artifact) do\n    issues\n") + len("  def validate(issues, artifact) do\n    issues\n")
# end of the pipeline: first "\n  end\n" after a at 2-space indent
b = s.index("\n  end\n", a)
body = s[a:b]
chunks, cur = [], []
for ln in body.split("\n"):
    if ln.startswith("    |> ") and cur:
        chunks.append("\n".join(cur)); cur = []
    cur.append(ln)
chunks.append("\n".join(cur))
A = re.compile(r"\s*\|> ([\w.]+)\.validate\(\s*artifact\s*\)$")
B = re.compile(r'\s*\|> ([\w.]+)\.(\w+)\(\s*"\$\.(\w+)",\s*Map\.get\(artifact, "(\w+)"\)\s*\)$')
C = re.compile(r'\s*\|> ([\w.]+)\.(\w+)\(\s*Map\.get\(artifact, "(\w+)"\)\s*\)$')
keep, table = [], []
for c in chunks:
    if m := A.fullmatch(c): table.append(f"    {{:artifact, {m.group(1)}}}")
    elif (m := B.fullmatch(c)) and m.group(3) == m.group(4):
        table.append(f'    {{:field, "{m.group(3)}", {m.group(1)}, :{m.group(2)}}}')
    elif m := C.fullmatch(c): table.append(f'    {{:value, "{m.group(3)}", {m.group(1)}, :{m.group(2)}}}')
    else: keep.append(c)
new_body = "\n".join(keep) + "\n    |> run_declared_checks(artifact)"
engine = '''
  defp run_declared_checks(issues, artifact),
    do: Enum.reduce(@declared_checks, issues, &run_declared_check(&1, &2, artifact))

  defp run_declared_check({:artifact, module}, issues, artifact),
    do: module.validate(issues, artifact)

  defp run_declared_check({:field, field, module, fun}, issues, artifact),
    do: apply(module, fun, [issues, "$." <> field, Map.get(artifact, field)])

  defp run_declared_check({:value, field, module, fun}, issues, artifact),
    do: apply(module, fun, [issues, Map.get(artifact, field)])
'''
attr = ("  # Steps of `validate/2` that follow one of three shapes, in declaration order:\n"
        "  #   {:artifact, Module}          Module.validate(issues, artifact)\n"
        "  #   {:field, field, Module, fun} Module.fun(issues, \"$.\" <> field, artifact[field])\n"
        "  #   {:value, field, Module, fun} Module.fun(issues, artifact[field])\n"
        "  @declared_checks [\n" + ",\n".join(table) + "\n  ]\n\n")
s = s[:a] + new_body + s[b:]
i = s.index("  def validate(issues, artifact) do")
s = s[:i] + attr + s[i:]
j = s.index("\n  end\n", s.index("  def validate(issues, artifact) do")) + len("\n  end\n")
s = s[:j] + engine + s[j:]
open(F, "w").write(s)
print(len(table), "declared,", len(keep), "kept")
