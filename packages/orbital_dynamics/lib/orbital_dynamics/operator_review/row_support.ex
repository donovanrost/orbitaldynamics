defmodule OrbitalDynamics.OperatorReview.RowSupport do
  @moduledoc """
  The helpers every operator review row builder shares: encoding, row ids, the approval policy
  context of a source row (`policy_bound/1`), provider results and the package wrapper.
  """

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.CadenceImport.ProviderResultNormalization
  alias OrbitalDynamics.OperatorReview.{Capabilities, PackageBuilder}

  @schema_contract "operator_review_package.v1"

  defdelegate encode_value(value), to: Encoding
  defdelegate stringify_keys(value), to: Encoding
  defdelegate compact_map(map), to: Encoding

  defdelegate provider_result_artifact_value(value),
    to: ProviderResultNormalization,
    as: :artifact_value

  @doc "A review row id from its parts (empty parts dropped, joined with `:`)."
  def review_id(parts) do
    parts
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&encode_value/1)
    |> Enum.join(":")
  end

  @doc "The first map of a list, or `%{}`."
  def first_map(values) when is_list(values), do: Enum.find(values, %{}, &is_map/1)
  def first_map(_values), do: %{}

  @doc "The map when it has entries, else `nil`."
  def non_empty_map(%{} = map) when map_size(map) > 0, do: map
  def non_empty_map(_map), do: nil

  @doc "The package of `rows` of one source artifact."
  def build_package(rows, source_artifact_type, source_artifact_id, provenance) do
    PackageBuilder.build(
      rows,
      source_artifact_type,
      source_artifact_id,
      provenance,
      @schema_contract,
      Capabilities.model_limits()
    )
  end

  @doc """
  The approval policy values of a source row, bound for `Orbital.Lineage.Rows`
  (see `OrbitalDynamics.CampaignEvidence.Families.PolicyFields`).
  """
  def policy_bound(row) do
    %{
      requirement: row["approval_requirements"] |> first_map() |> stringify_keys(),
      rule_match: row["approval_rule_matches"] |> first_map() |> stringify_keys(),
      policy_decision: stringify_keys(row["policy_decision"] || %{}),
      policy_escalation: row |> matched_policy_escalation() |> stringify_keys()
    }
  end

  @doc "The policy escalation of a row that matches its preferred rule."
  def matched_policy_escalation(row) do
    preferred_rule_id =
      row
      |> preferred_approval_rule_match()
      |> Map.get("rule_id")

    rule_ids =
      row
      |> Map.get("approval_rule_matches", [])
      |> List.wrap()
      |> Enum.map(&Map.get(&1, "rule_id"))
      |> Enum.reject(&is_nil/1)

    escalations =
      row
      |> get_in(["policy_decision", "escalations"])
      |> List.wrap()
      |> Enum.filter(&is_map/1)

    escalation =
      Enum.find(escalations, &(Map.get(&1, "rule_id") == preferred_rule_id)) ||
        Enum.find(escalations, &(Map.get(&1, "rule_id") in rule_ids)) ||
        List.first(escalations) ||
        row
        |> Map.get("approval_rule_matches", [])
        |> List.wrap()
        |> Enum.find(&policy_escalation_context?/1)

    escalation || %{}
  end

  @doc "The rule match of a row that fits its approval status (or the first one)."
  def preferred_approval_rule_match(%{} = row) do
    preferred_classification =
      row["approval_status"] || get_in(row, ["policy_decision", "classification"])

    preferred_approval_rule_match(row["approval_rule_matches"], preferred_classification)
  end

  def preferred_approval_rule_match(rule_matches, preferred_classification)
      when is_list(rule_matches) do
    rule_matches =
      rule_matches
      |> Enum.filter(&is_map/1)
      |> Enum.map(&stringify_keys/1)

    Enum.find(rule_matches, &(&1["classification"] == preferred_classification)) ||
      List.first(rule_matches) ||
      %{}
  end

  def preferred_approval_rule_match(_rule_matches, _preferred_classification), do: %{}

  defp policy_escalation_context?(%{} = row) do
    Enum.any?(
      ["escalation_level", "escalation_queue", "escalation_role", "required_authority", "sla_s"],
      &Map.has_key?(row, &1)
    )
  end

  defp policy_escalation_context?(_row), do: false

  def stable_id_fragment(nil), do: nil

  def stable_id_fragment(value) when is_binary(value) do
    value
    |> String.replace(~r/[^A-Za-z0-9._:@-]/, "_")
    |> String.trim("_")
    |> case do
      "" ->
        "root"

      fragment ->
        if Regex.match?(~r/^[A-Za-z0-9]/, fragment) do
          fragment
        else
          "path:#{fragment}"
        end
    end
  end

  def stable_id_fragment(value), do: encode_value(value)
end
