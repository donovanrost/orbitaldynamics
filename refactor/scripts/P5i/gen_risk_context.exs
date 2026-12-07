# One-shot generator (P5i): evaluates the per-family RiskContext declarations and writes the
# vocabulary and the declaration table modules that replace them. Run before deleting the
# per-family files: `mix run refactor/scripts/P5i/gen_risk_context.exs OUT_DIR SNAPSHOT`.
[out, snap] = System.argv()
alias Orbital.CampaignEvidence.Families.RiskContext, as: Registry

decls =
  for f <- Registry.families() do
    mod = Module.concat([Orbital.CampaignEvidence.Families, Macro.camelize(Atom.to_string(f)), :RiskContext])
    {f, mod.declaration()}
  end

File.write!(snap, :erlang.term_to_binary(decls))

counts =
  for {_f, d} <- decls, {n, s} <- d.fields, reduce: %{} do
    acc -> Map.update(acc, n, %{s => 1}, fn m -> Map.update(m, s, 1, &(&1 + 1)) end)
  end

vocab =
  for {n, m} <- counts, Enum.sum(Map.values(m)) >= 2, into: %{} do
    {s, _} = Enum.max_by(m, &elem(&1, 1))
    {n, s}
  end

vocab_src =
  vocab |> Enum.sort() |> Enum.map_join(",\n", fn {n, s} -> "    #{inspect(n)} => #{inspect(s, limit: :infinity)}" end)

File.write!(Path.join(out, "vocabulary.ex"), """
defmodule Orbital.CampaignEvidence.Families.RiskContext.Vocabulary do
  @moduledoc \"\"\"
  The shared risk-context field vocabulary: each context field name that more than one family
  collects, with the risk key (or keys) it reads. A declaration names such a field by its bare
  name; a family whose source differs spells the `{name, source}` pair out.
  \"\"\"

  @fields %{
#{vocab_src}
  }

  @doc "The field name to risk-key source map."
  @spec fields() :: %{String.t() => term()}
  def fields, do: @fields
end
""")

runs = fn fields ->
  fields
  |> Enum.map(fn {n, s} -> if vocab[n] == s, do: {:v, n}, else: {:t, {n, s}} end)
  |> Enum.chunk_by(&elem(&1, 0))
  |> Enum.map(fn
    [{:v, _} | _] = run -> "~w(" <> Enum.map_join(run, " ", &elem(&1, 1)) <> ")"
    run -> inspect(Enum.map(run, &elem(&1, 1)), limit: :infinity, pretty: false)
  end)
  |> Enum.join(" ++ ")
end

render = fn list ->
  Enum.map_join(list, ",\n", fn {f, d} ->
    "    #{f}: %{prefix: #{inspect(d.prefix)}, match: #{inspect(d.match, limit: :infinity)}, fields: #{runs.(d.fields)}}"
  end)
end

{timeline, other} = Enum.split_with(decls, fn {f, _} -> String.starts_with?(Atom.to_string(f), "timeline_") end)

File.write!(Path.join(out, "declarations.ex"), """
defmodule Orbital.CampaignEvidence.Families.RiskContext.Declarations do
  @moduledoc \"\"\"
  The risk-context declarations of the non-timeline families, as one table: which risk rows belong
  to the family (`match`) and which of their values a recommendation collects (`fields`; a bare
  name comes from `RiskContext.Vocabulary`). The timeline families are in
  `RiskContext.Declarations.Timeline`. The engine is `Orbital.Lineage.Context`; the registry that
  reads the tables is `Orbital.CampaignEvidence.Families.RiskContext`.
  \"\"\"

  @declarations [
#{render.(other)}
  ]

  @doc "The `{family, declaration}` pairs (fields still carry bare vocabulary names)."
  @spec table() :: [{atom(), map()}]
  def table, do: @declarations
end
""")

File.write!(Path.join(out, "declarations_timeline.ex"), """
defmodule Orbital.CampaignEvidence.Families.RiskContext.Declarations.Timeline do
  @moduledoc \"\"\"
  The risk-context declarations of the timeline families (see
  `Orbital.CampaignEvidence.Families.RiskContext.Declarations`).
  \"\"\"

  @declarations [
#{render.(timeline)}
  ]

  @doc "The `{family, declaration}` pairs (fields still carry bare vocabulary names)."
  @spec table() :: [{atom(), map()}]
  def table, do: @declarations
end
""")
