defmodule Orbital.CampaignEvidence.Families.RiskContext do
  @moduledoc """
  The risk-context stage's registry: the recommendation context each family's risk rows
  contribute. Declarations live in the table `RiskContext.Declarations` (field names from
  `RiskContext.Vocabulary`); the engine is `Orbital.Lineage.Context`.

  `all/1` is the whole recommendation context: the contexts of every family, merged (their keys
  are disjoint, which the registry test checks).
  """

  alias Orbital.CampaignEvidence.Families.RiskContext.{Declarations, Vocabulary}
  alias Orbital.Lineage.Context

  @declarations (Declarations.table() ++ Declarations.Timeline.table())
                |> Map.new(fn {family, declaration} ->
                  fields =
                    Enum.map(declaration.fields, fn
                      {_name, _source} = field -> field
                      name -> {name, Map.fetch!(Vocabulary.fields(), name)}
                    end)

                  {family, %{declaration | fields: fields}}
                end)

  # Contexts the contracts and the manifest rows treat as one unit.
  @groups %{
    validation_refresh: [
      :freshness,
      :model_acceptance,
      :refresh_budget,
      :schema_validation,
      :validation_safety_case
    ]
  }

  @doc "The families that contribute a recommendation context, sorted."
  def families, do: @declarations |> Map.keys() |> Enum.sort()

  @doc "The contexts, sorted: every family that is in no group, and each group."
  def contexts do
    grouped = @groups |> Map.values() |> List.flatten()
    Enum.sort((families() -- grouped) ++ Map.keys(@groups))
  end

  @doc "The context keys of `context` (a family or a group)."
  def context_keys(context), do: context |> members() |> Enum.flat_map(&family_keys/1)

  @doc "Every context key of every family, in registry order."
  def all_context_keys, do: Enum.flat_map(families(), &family_keys/1)

  @doc "The `{key, risk keys}` pairs of `context` (the keys carry the family prefix)."
  def field_pairs(context),
    do: context |> members() |> Enum.flat_map(&(&1 |> declaration() |> Context.field_pairs()))

  @doc "The context a family or group contributes for the `risks` of a recommendation."
  def context(context, risks) do
    context
    |> members()
    |> Enum.reduce(%{}, fn family, merged ->
      Map.merge(merged, family |> declaration() |> Context.context(risks))
    end)
  end

  @doc """
  The context of every family for the `risks` of a recommendation. `inputs` replaces the risks one
  family reads (`%{resource_margin: rows}`).
  """
  def all(risks, inputs \\ %{}) do
    Enum.reduce(families(), %{}, fn family, context ->
      Map.merge(context, context(family, Map.get(inputs, family, risks)))
    end)
  end

  defp members(context), do: Map.get(@groups, context, [context])
  defp family_keys(family), do: family |> declaration() |> Context.context_keys()
  defp declaration(family), do: Map.fetch!(@declarations, family)
end
