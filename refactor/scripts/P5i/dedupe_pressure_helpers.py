"""P5i: replace exact-duplicate private helpers and the single-event branch template in
orbital_replanning_evidence with calls into Orbital.ReplanningEvidence.PressureSupport.
Usage: dedupe_pressure_helpers.py PACKAGE_LIB_DIR. Only exact textual matches are rewritten."""
import re, sys, glob
root = sys.argv[1]
SUP = "Orbital.ReplanningEvidence.PressureSupport"
helpers = {
 "operator_review_trust_boundary": ('''  defp operator_review_trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end
''', 1),
 "put_operator_review_row_fallback": ('''  defp put_operator_review_row_fallback(source, row, field, row_field) do
    row_field = row_field || field

    case Map.get(source, field) do
      value when value in [nil, ""] -> put_if_present(source, field, row[row_field])
      _value -> source
    end
  end
''', 4),
 "put_if_present": ('''  defp put_if_present(map, _key, value) when value in [nil, ""], do: map
  defp put_if_present(map, key, value), do: Map.put(map, key, value)
''', 3),
 "feedback_event_trust_boundary": ('''  defp feedback_event_trust_boundary(trust_boundary, field, key) do
    TrustBoundaries.event_boundary(trust_boundary, field, key)
  end
''', 3),
}
low = ['''  defp low_feedback_factor?(factor, threshold) when is_number(factor) and is_number(threshold),
    do: factor < threshold

  defp low_feedback_factor?(_factor, _threshold), do: false
''', '''  defp low_feedback_factor?(factor, threshold)
       when is_number(factor) and is_number(threshold),
       do: factor < threshold

  defp low_feedback_factor?(_factor, _threshold), do: false
''']
branch_tpl = re.compile(r'''  def pressure_branch\(row, source_path, index\) do
    case pressure_event\(row, source_path\) do
      nil ->
        \[\]

      event ->
        identity = pressure_identity\(row, index\)

        \[
          %\{
            "id" => "(?P<id>[^"#]*)#\{identity\}",
            "label" => "(?P<label>[^"#]*)#\{identity\}",
            "events" => \[event\],
            "metadata" => %\{"derived_source" => source_path\}
          \}
        \]
    end
  end
''')
from_tpl = re.compile(r'''  def pressure_branches_from_sources\(sources\) do
    sources
    \|> (?P<m>\w+)\.pressure_rows\(\)
    \|> Enum.flat_map\(fn \{row, source_path, index\} ->
      pressure_branch\(row, source_path, index\)
    end\)
  end
''')
changed = {}
for path in sorted(glob.glob(root + "/*.ex")):
    if path.endswith("pressure_support.ex"):
        continue
    s = o = open(path).read()
    imports = set()
    for name, (text, _n) in helpers.items():
        if text in s:
            s = s.replace(text + "\n", "").replace(text, "")
            imports.add(name)
    for t in low:
        if t in s:
            s = s.replace(t + "\n", "").replace(t, ""); imports.add("low_feedback_factor?")
    # the fallback helper calls put_if_present; keep the import consistent
    if "put_operator_review_row_fallback" in imports:
        imports.add("put_if_present")
    uses_branch = False
    m = branch_tpl.search(s)
    if m:
        s = branch_tpl.sub(lambda m: '''  def pressure_branch(row, source_path, index) do
    row
    |> pressure_event(source_path)
    |> PressureSupport.event_branch(
      {"%s", "%s"},
      source_path,
      fn -> pressure_identity(row, index) end
    )
  end
''' % (m.group("id"), m.group("label")), s)
        uses_branch = True
    f = from_tpl.search(s)
    if f:
        s = from_tpl.sub(lambda f: '''  def pressure_branches_from_sources(sources) do
    PressureSupport.branches_from_sources(sources, &%s.pressure_rows/1, &pressure_branch/3)
  end
''' % f.group("m"), s)
        uses_branch = True
    if s == o:
        continue
    lines = []
    if imports:
        lines.append("  import %s,\n    only: [%s]\n" % (SUP, ", ".join(sorted("%s: %d" % (n, helpers[n][1] if n in helpers else 2) for n in imports))))
    if uses_branch:
        lines.append("  alias %s\n" % SUP)
    ins = "\n".join(lines)
    # insert before the first alias/import line, else after the moduledoc
    mm = re.search(r"^  (alias|import|require) ", s, re.M)
    if mm:
        s = s[:mm.start()] + ins + "\n" + s[mm.start():]
    else:
        mm = re.search(r'@moduledoc (false|""".*?""")\n\n', s, re.S)
        s = s[:mm.end()] + ins + "\n" + s[mm.end():]
    open(path, "w").write(s)
    changed[path] = sorted(imports)
print(len(changed), "files changed")
