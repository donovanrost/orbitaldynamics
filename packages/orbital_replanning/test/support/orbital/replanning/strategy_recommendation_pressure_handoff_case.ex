defmodule Orbital.Replanning.StrategyRecommendationPressureHandoffCase do
  @moduledoc false
  # Shared setup and assertions for the strategy recommendation pressure handoff tests. The tests
  # are split into several modules so ExUnit runs them in parallel.

  use ExUnit.CaseTemplate

  import ExUnit.Assertions

  alias Orbital.CampaignEvidence.Families.RiskContext
  alias Orbital.Campaign.Planner.StrategyRecommendationPressureEventsFixture

  @artifact_context_key {__MODULE__, :artifacts}

  using do
    quote do
      # Each handoff field is exercised against a 2.8 MB strategy (roughly 0.35 s per test, 950
      # tests): about 6 CPU-minutes, so the fast run leaves these out. The full run spreads them
      # over the cores.
      @moduletag :exhaustive

      import Orbital.Replanning.StrategyRecommendationPressureHandoffCase
    end
  end

  setup_all do
    {:ok,
     artifact: StrategyRecommendationPressureEventsFixture.artifact(),
     invalid_contact_intent_artifact:
       StrategyRecommendationPressureEventsFixture.invalid_contact_intent_artifact()}
  end

  setup %{artifact: artifact, invalid_contact_intent_artifact: invalid_contact_intent_artifact} do
    Process.put(@artifact_context_key, {artifact, invalid_contact_intent_artifact})
    :ok
  end

  def artifact do
    {artifact, _invalid_contact_intent_artifact} = Process.get(@artifact_context_key)
    artifact
  end

  def invalid_contact_intent_artifact do
    {_artifact, invalid_contact_intent_artifact} = Process.get(@artifact_context_key)
    invalid_contact_intent_artifact
  end

  def assert_risk_expiration_context_contract(
        artifact,
        field,
        {identity_field, identity_value},
        expected_status
      ) do
    stale_status = if expected_status == "active", do: "expired", else: "active"

    assert_risk_context_contract(
      artifact,
      field,
      {identity_field, identity_value},
      "station_reservation_expiration_status",
      [expected_status],
      [stale_status]
    )
  end

  def assert_risk_context_contract(
        artifact,
        field,
        {identity_field, identity_value},
        source_field,
        expected_value,
        stale_value
      ) do
    assert_risk_context_contract(
      artifact,
      field,
      {identity_field, identity_value},
      source_field,
      expected_value,
      stale_value,
      :drop_field
    )
  end

  def assert_risk_context_contract(
        artifact,
        field,
        {identity_field, identity_value},
        source_field,
        expected_value,
        stale_value,
        legacy_mode
      ) do
    recommendation_review_row =
      Enum.find(
        artifact["operator_review_package"]["rows"],
        &(&1["review_type"] == "strategy_recommendation")
      )

    selected_import_row =
      Enum.find(
        artifact["scheduler_handoff_manifest"]["rows"],
        &(&1["import_action"] == "import_strategy_recommendation" and &1["selected"] == true)
      )

    review_import =
      Orbital.Review.HandoffManifest.manifest(artifact["operator_review_package"])

    review_import_row =
      Enum.find(
        review_import["rows"],
        &(&1["source_review_type"] == "strategy_recommendation")
      )

    assert recommendation_review_row[field] == expected_value
    assert selected_import_row[field] == expected_value
    assert review_import_row[field] == expected_value
    assert review_import_row["source_review_row"][field] == expected_value

    recommendation_review_index =
      Enum.find_index(
        artifact["operator_review_package"]["rows"],
        &(&1["id"] == recommendation_review_row["id"])
      )

    missing_review_context =
      update_in(
        artifact["operator_review_package"],
        ["rows", Access.at(recommendation_review_index)],
        &Map.delete(&1, field)
      )

    assert {:error, missing_review_context_report} =
             Orbital.Artifact.Catalog.validate(missing_review_context)

    assert Enum.any?(
             missing_review_context_report["errors"],
             &(&1["path"] == "$.rows[#{recommendation_review_index}].#{field}")
           )

    legacy_review_context =
      update_in(
        artifact["operator_review_package"],
        ["rows", Access.at(recommendation_review_index)],
        &legacy_risk_context_row(
          &1,
          field,
          identity_field,
          identity_value,
          source_field,
          legacy_mode
        )
      )

    assert {:ok, _legacy_review_context} =
             Orbital.Artifact.Catalog.validate(legacy_review_context)

    selected_import_index =
      Enum.find_index(
        artifact["scheduler_handoff_manifest"]["rows"],
        &(&1["id"] == selected_import_row["id"])
      )

    stale_selected_context =
      update_in(
        artifact["scheduler_handoff_manifest"],
        ["rows", Access.at(selected_import_index)],
        &Map.put(&1, field, stale_value)
      )

    assert {:error, stale_selected_context_report} =
             Orbital.Artifact.Catalog.validate(stale_selected_context)

    assert Enum.any?(
             stale_selected_context_report["errors"],
             &(&1["path"] == "$.rows[#{selected_import_index}].#{field}")
           )

    review_import_index =
      Enum.find_index(review_import["rows"], &(&1["id"] == review_import_row["id"]))

    missing_review_import_context =
      update_in(
        review_import,
        ["rows", Access.at(review_import_index)],
        &Map.delete(&1, field)
      )

    assert {:error, missing_review_import_context_report} =
             Orbital.Artifact.Catalog.validate(missing_review_import_context)

    assert Enum.any?(
             missing_review_import_context_report["errors"],
             &(&1["path"] == "$.rows[#{review_import_index}].#{field}")
           )
  end

  def legacy_risk_context_row(
        row,
        field,
        identity_field,
        identity_value,
        source_fields,
        :drop_field
      ) do
    row
    |> Map.delete(field)
    |> update_in(["source_recommendation", "risks_remaining"], fn risks ->
      Enum.map(risks, fn risk ->
        if risk_identity_matches?(risk, identity_field, identity_value) do
          Enum.reduce(List.wrap(source_fields), risk, &Map.delete(&2, &1))
        else
          risk
        end
      end)
    end)
    |> update_in(["source_recommendation", "explanation"], fn explanation ->
      Enum.map(explanation, fn explanation_row ->
        if risk_identity_matches?(explanation_row, identity_field, identity_value) do
          Enum.reduce(List.wrap(source_fields), explanation_row, &Map.delete(&2, &1))
        else
          explanation_row
        end
      end)
    end)
    |> sync_mutated_risk_contexts()
  end

  def legacy_risk_context_row(
        row,
        field,
        identity_field,
        identity_value,
        _source_field,
        :drop_risk
      ) do
    risks =
      row
      |> get_in(["source_recommendation", "risks_remaining"])
      |> Enum.reject(&risk_identity_matches?(&1, identity_field, identity_value))

    row
    |> Map.delete(field)
    |> put_in(["source_recommendation", "risks_remaining"], risks)
    |> Map.put("risk_count", length(risks))
    |> sync_mutated_risk_contexts()
  end

  def stale_context_value([_, _ | _] = values), do: Enum.reverse(values)
  def stale_context_value([value]) when is_boolean(value), do: [not value]
  def stale_context_value([value]) when is_integer(value), do: [value + 1]
  def stale_context_value([value]) when is_float(value), do: [value + 1.0]
  def stale_context_value([value]) when is_binary(value), do: ["stale_" <> value]
  def stale_context_value([values]) when is_list(values), do: [Enum.reverse(values)]

  def stale_context_value([%{} = value]) do
    {key, current_value} = Enum.at(value, 0)
    [Map.put(value, key, stale_context_scalar(current_value))]
  end

  def stale_context_scalar(value) when is_boolean(value), do: not value
  def stale_context_scalar(value) when is_integer(value), do: value + 1
  def stale_context_scalar(value) when is_float(value), do: value + 1.0
  def stale_context_scalar(value) when is_binary(value), do: "stale_" <> value
  def stale_context_scalar([value | rest]), do: [stale_context_scalar(value) | rest]

  def sync_mutated_risk_contexts(row) do
    risks = get_in(row, ["source_recommendation", "risks_remaining"])

    context_keys =
      RiskContext.context_keys(:resource_filter) ++
        RiskContext.context_keys(:resource_margin) ++
        RiskContext.context_keys(:resource_projection) ++
        RiskContext.context_keys(:execution_success_feedback) ++
        RiskContext.context_keys(:relay_data_path) ++
        RiskContext.context_keys(:objective_satisfaction) ++
        RiskContext.context_keys(:operational_feedback) ++
        RiskContext.context_keys(:timeline_activity_lifecycle_state) ++
        RiskContext.context_keys(:timeline_preservation) ++
        RiskContext.context_keys(:timeline_activity_precondition) ++
        RiskContext.context_keys(:timeline_integrity) ++
        RiskContext.context_keys(:validation_refresh)

    context =
      RiskContext.context(:resource_filter, risks)
      |> Map.merge(RiskContext.context(:resource_margin, risks))
      |> Map.merge(RiskContext.context(:resource_projection, risks))
      |> Map.merge(RiskContext.context(:execution_success_feedback, risks))
      |> Map.merge(RiskContext.context(:relay_data_path, risks))
      |> Map.merge(RiskContext.context(:objective_satisfaction, risks))
      |> Map.merge(RiskContext.context(:operational_feedback, risks))
      |> Map.merge(RiskContext.context(:timeline_activity_lifecycle_state, risks))
      |> Map.merge(RiskContext.context(:timeline_preservation, risks))
      |> Map.merge(RiskContext.context(:timeline_activity_precondition, risks))
      |> Map.merge(RiskContext.context(:timeline_integrity, risks))
      |> Map.merge(RiskContext.context(:validation_refresh, risks))

    row
    |> Map.drop(context_keys)
    |> Map.merge(context)
  end

  def risk_identity_matches?(risk, identity_field, identity_values)
      when is_list(identity_values) do
    risk[identity_field] in identity_values
  end

  def risk_identity_matches?(risk, identity_field, identity_value) do
    risk[identity_field] == identity_value
  end
end
