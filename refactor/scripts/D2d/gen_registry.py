"""D2d: write families/risk_context.ex from the families/<family>/risk_context.ex files."""
import os
base = "packages/orbital_dynamics/lib/orbital_dynamics/campaign_evidence/families"
fams = sorted(d for d in os.listdir(base) if os.path.exists(f"{base}/{d}/risk_context.ex"))
ns = "OrbitalDynamics.CampaignEvidence.Families"
camel = lambda f: "".join(w.capitalize() for w in f.split("_"))
entries = ",\n".join(f"    {f}: {ns}.{camel(f)}.RiskContext" for f in fams)
open(f"{base}/risk_context.ex", "w").write(f'''defmodule {ns}.RiskContext do
  @moduledoc """
  The risk-context stage's registry: the recommendation context each family's risk rows
  contribute. Declarations live in `Families.<Family>.RiskContext.declaration/0`; the engine is
  `Orbital.Lineage.Context`.

  `all/1` is the whole recommendation context: the contexts of every family, merged (their keys
  are disjoint, which the registry test checks).
  """

  alias Orbital.Lineage.Context

  @families %{{
{entries}
  }}

  # Contexts the contracts and the manifest rows treat as one unit.
  @groups %{{
    validation_refresh: [:freshness, :model_acceptance, :refresh_budget, :schema_validation, :validation_safety_case]
  }}

  @doc "The families that contribute a recommendation context, sorted."
  def families, do: @families |> Map.keys() |> Enum.sort()

  @doc "The contexts, sorted: every family that is in no group, and each group."
  def contexts do
    grouped = @groups |> Map.values() |> List.flatten()
    Enum.sort((families() -- grouped) ++ Map.keys(@groups))
  end

  @doc "The context keys of `context` (a family or a group)."
  def context_keys(context), do: context |> members() |> Enum.flat_map(&family_keys/1)

  @doc "Every context key of every family, in registry order."
  def all_context_keys, do: Enum.flat_map(families(), &family_keys/1)

  @doc "The `{{key, risk keys}}` pairs of `context` (the keys carry the family prefix)."
  def field_pairs(context),
    do: context |> members() |> Enum.flat_map(&(&1 |> declaration() |> Context.field_pairs()))

  @doc "The context a family or group contributes for the `risks` of a recommendation."
  def context(context, risks) do
    context
    |> members()
    |> Enum.reduce(%{{}}, fn family, merged ->
      Map.merge(merged, family |> declaration() |> Context.context(risks))
    end)
  end

  @doc """
  The context of every family for the `risks` of a recommendation. `inputs` replaces the risks one
  family reads (`%{{resource_margin: rows}}`).
  """
  def all(risks, inputs \\\\ %{{}}) do
    Enum.reduce(families(), %{{}}, fn family, context ->
      Map.merge(context, context(family, Map.get(inputs, family, risks)))
    end)
  end

  defp members(context), do: Map.get(@groups, context, [context])
  defp family_keys(family), do: family |> declaration() |> Context.context_keys()
  defp declaration(family), do: @families |> Map.fetch!(family) |> then(& &1.declaration())
end
''')
