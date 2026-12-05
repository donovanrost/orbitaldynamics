"""D2d: collapse PressureRiskFields and its five submodules into one table of field lists."""
import re, sys
sys.path.insert(0, "refactor/scripts/D2d")
from oldsrc import read
D = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner/"
lists = {}
for f in ["pressure_risk_fields.ex"] + [f"pressure_risk_fields/{x}.ex" for x in ["communications", "governance", "operational_feedback", "source_reports", "timeline"]]:
    s = read(D + f)
    for m in re.finditer(r"\n  def (\w+) do\n    \[(.*?)\n    \]\n  end", s, re.S):
        name, body = m.groups()
        items = re.findall(r'"([^"]+)"', body)
        assert len(items) == len(re.findall(r"\S+", re.sub(r'"[^"]*"', "X", body).replace(",", " "))), name
        lists[name] = items
fields_fun = read(D + "pressure_risk_fields.ex")
mapped = dict(re.findall(r"def fields\(:(\w+)\), do: (\w+)\(\)", fields_fun))
print(len(lists), "lists;", len(mapped), "in fields/1")
def wrap(items, indent):
    out, cur = [], ""
    for w in items:
        if len(cur) + len(w) + 1 > 88 - indent and cur: out.append(cur); cur = w
        else: cur = (cur + " " + w).strip()
    out.append(cur)
    return ("\n" + " " * indent).join(out)
entries = ",\n".join(f"    {n}: ~w(\n      {wrap(lists[n], 6)}\n    )" for n in sorted(lists))
open(D + "pressure_risk_fields.ex", "w").write(f'''defmodule OrbitalDynamics.CampaignPlanner.PressureRiskFields do
  @moduledoc """
  The fields each kind of pressure indicator (and the recommendation risk context built from it)
  carries. One table: `fields(kind)` is the list of the kind's field names.
  """

  @fields [
{entries}
  ]

  @doc "The field names of the pressure indicator `kind`."
  @spec fields(atom()) :: [String.t()]
  def fields(kind), do: Keyword.fetch!(@fields, kind)

  @doc "The kinds that have a field list, sorted."
  @spec kinds() :: [atom()]
  def kinds, do: Keyword.keys(@fields)
end
''')
