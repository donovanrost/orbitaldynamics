defmodule Orbital.Replanning.Strategy.PressureHandoff.Case do
  @moduledoc false
  # Shared setup and assertions for the strategy recommendation pressure handoff tests. The tests
  # are split into several modules so ExUnit runs them in parallel.
  #
  # Every contract test asserts that one handoff field stays source exact: it is carried from the
  # strategy recommendation review row to the selected import row and the review-import row, and
  # drift (a missing or stale value) is rejected by the owning contract. Validating a 2.8 MB
  # strategy per test is what made these tests slow, so the contract assertions are batched:
  #
  #   * `assert_risk_context_contract/6,7` and `assert_risk_expiration_context_contract/4` are
  #     macros that record each test's field at compile time;
  #   * `setup_all` derives the review, import and review-import rows once and applies the
  #     mutations of every recorded field to one copy of each nested artifact (one validation per
  #     artifact instead of one per test);
  #   * each test then asserts its own field's expectations against the shared reports. Errors
  #     are located by path, so a field is only accepted when the validator reports that field.
  #
  # The nested review package, handoff manifest and review-import manifest are validated through
  # their own contracts rather than inside the full strategy.

  use ExUnit.CaseTemplate

  import ExUnit.Assertions

  alias Orbital.CampaignEvidence.Families.RiskContext
  alias Orbital.Campaign.Planner.StrategyRecommendationPressureEventsFixture

  @artifact_context_key {__MODULE__, :artifacts}
  @batch_context_key {__MODULE__, :batches}

  using do
    quote do
      import Orbital.Replanning.Strategy.PressureHandoff.Case

      Module.register_attribute(__MODULE__, :pressure_handoff_contracts, accumulate: true)
      @before_compile Orbital.Replanning.Strategy.PressureHandoff.Case
    end
  end

  defmacro __before_compile__(env) do
    specs = env.module |> Module.get_attribute(:pressure_handoff_contracts) |> Enum.reverse()

    quote do
      @doc false
      def __pressure_handoff_contracts__, do: unquote(Macro.escape(specs))
    end
  end

  setup_all %{module: module} do
    artifact = StrategyRecommendationPressureEventsFixture.artifact()

    specs = module.__pressure_handoff_contracts__()

    # Modules of contract tests only need their outcomes; every test process receives a copy of
    # whatever this returns, so the 2.8 MB strategy is kept only for modules that read it.
    {:ok,
     artifact: if(specs == [], do: artifact), contract_batches: contract_batches(specs, artifact)}
  end

  setup %{artifact: artifact, contract_batches: batches} do
    Process.put(@artifact_context_key, artifact)
    Process.put(@batch_context_key, batches)
    :ok
  end

  def artifact, do: Process.get(@artifact_context_key)

  @doc """
  Asserts that `field` of the strategy recommendation review row, the selected import row and the
  review-import row equals `expected_value`, that dropping it from the review row, the import row
  or the review-import row is rejected, that a stale value on the import row is rejected, and
  that a legacy review row without it (and without its source risk fields) stays valid.

  The first argument names the fixture (`artifact()` or `invalid_contact_intent_artifact()`); the
  macro only inspects it, the work happens in `setup_all`.
  """
  defmacro assert_risk_context_contract(
             artifact,
             field,
             identity,
             source_field,
             expected_value,
             stale_value,
             legacy_mode \\ :drop_field
           ) do
    record_contract(__CALLER__, artifact, %{
      field: field,
      identity: identity,
      source_field: source_field,
      expected: expected_value,
      stale: stale_value,
      legacy_mode: legacy_mode
    })
  end

  defmacro assert_risk_expiration_context_contract(artifact, field, identity, expected_status) do
    {expected_status, _binding} = Code.eval_quoted(expected_status, [], __CALLER__)
    stale_status = if expected_status == "active", do: "expired", else: "active"

    record_contract(__CALLER__, artifact, %{
      field: field,
      identity: identity,
      source_field: "station_reservation_expiration_status",
      expected: [expected_status],
      stale: [stale_status],
      legacy_mode: :drop_field
    })
  end

  defp record_contract(caller, artifact, spec) do
    spec =
      spec
      |> Map.new(fn {key, ast} -> {key, ast |> Code.eval_quoted([], caller) |> elem(0)} end)
      |> Map.put(:fixture, fixture_name(artifact))

    Module.put_attribute(caller.module, :pressure_handoff_contracts, spec)

    quote do
      assert_contract(unquote(Macro.escape(spec)))
    end
  end

  defp fixture_name({:artifact, _meta, context}) when context == [] or is_atom(context),
    do: :valid

  defp fixture_name({:invalid_contact_intent_artifact, _meta, []}), do: :invalid_contact_intent

  def assert_contract(spec) do
    outcome =
      @batch_context_key
      |> Process.get()
      |> Map.fetch!(spec.fixture)
      |> Map.fetch!(spec)

    assert outcome.review_value == outcome.expected
    assert outcome.import_value == outcome.expected
    assert outcome.review_import_value == outcome.expected
    assert outcome.review_import_source_value == outcome.expected

    for {path, reported?} <- [
          outcome.missing_review,
          outcome.stale_import,
          outcome.missing_review_import
        ] do
      assert reported?, "expected a validation error at #{path}"
    end

    assert {:ok, _legacy_review} = outcome.legacy_review
  end

  # One entry per fixture the module's tests use, mapping each recorded spec to its slim outcome
  # (the tests only receive this, not the strategy it was derived from).
  defp contract_batches(specs, artifact) do
    specs
    |> Enum.uniq()
    |> Enum.group_by(& &1.fixture)
    |> Map.new(fn {fixture, fixture_specs} ->
      base = base_rows(fixture_artifact(fixture, artifact))

      resolved =
        Enum.map(fixture_specs, fn spec -> {spec, resolve_spec(spec, base)} end)

      outcomes =
        resolved
        |> Enum.map(&elem(&1, 1))
        |> Enum.uniq()
        |> unique_field_batches()
        |> Enum.flat_map(&batch_outcomes(base, &1))
        |> Map.new()

      {fixture,
       Map.new(resolved, fn {spec, resolved_spec} -> {spec, outcomes[resolved_spec]} end)}
    end)
  end

  # `:review_row_value` stands for whatever the recommendation review row currently carries in the
  # field, `:stale_review_row_value` for a stale variant of it.
  defp resolve_spec(spec, base) do
    current = base.review_row[spec.field]

    %{
      spec
      | expected: if(spec.expected == :review_row_value, do: current, else: spec.expected),
        stale:
          if(spec.stale == :stale_review_row_value,
            do: stale_context_value(current),
            else: spec.stale
          )
    }
  end

  defp fixture_artifact(:valid, artifact), do: artifact

  defp fixture_artifact(:invalid_contact_intent, _artifact),
    do: StrategyRecommendationPressureEventsFixture.invalid_contact_intent_artifact()

  defp base_rows(artifact) do
    review_package = artifact["operator_review_package"]
    handoff_manifest = artifact["scheduler_handoff_manifest"]
    review_import = Orbital.Review.HandoffManifest.manifest(review_package)

    review_index =
      Enum.find_index(review_package["rows"], &(&1["review_type"] == "strategy_recommendation"))

    import_index =
      Enum.find_index(
        handoff_manifest["rows"],
        &(&1["import_action"] == "import_strategy_recommendation" and &1["selected"] == true)
      )

    review_import_index =
      Enum.find_index(
        review_import["rows"],
        &(&1["source_review_type"] == "strategy_recommendation")
      )

    %{
      review_package: review_package,
      handoff_manifest: handoff_manifest,
      review_import: review_import,
      review_index: review_index,
      import_index: import_index,
      review_import_index: review_import_index,
      review_row: Enum.at(review_package["rows"], review_index),
      import_row: Enum.at(handoff_manifest["rows"], import_index),
      review_import_row: Enum.at(review_import["rows"], review_import_index)
    }
  end

  # Specs mutate whole fields, so two specs on one field cannot share a mutated copy.
  defp unique_field_batches(specs) do
    Enum.reduce(specs, [], fn spec, batches ->
      case Enum.split_while(batches, fn batch -> Enum.any?(batch, &(&1.field == spec.field)) end) do
        {full, [batch | rest]} -> full ++ [[spec | batch] | rest]
        {full, []} -> full ++ [[spec]]
      end
    end)
  end

  defp batch_outcomes(base, specs) do
    fields = Enum.map(specs, & &1.field)

    missing_review_paths =
      base.review_package
      |> update_in(["rows", Access.at(base.review_index)], &Map.drop(&1, fields))
      |> error_paths()

    stale_import_paths =
      base.handoff_manifest
      |> update_in(["rows", Access.at(base.import_index)], fn row ->
        Enum.reduce(specs, row, &Map.put(&2, &1.field, &1.stale))
      end)
      |> error_paths()

    missing_review_import_paths =
      base.review_import
      |> update_in(["rows", Access.at(base.review_import_index)], &Map.drop(&1, fields))
      |> error_paths()

    legacy_reviews = legacy_review_results(base, specs)

    Enum.map(specs, fn spec ->
      field = spec.field
      review_path = "$.rows[#{base.review_index}].#{field}"
      import_path = "$.rows[#{base.import_index}].#{field}"
      review_import_path = "$.rows[#{base.review_import_index}].#{field}"

      {spec,
       %{
         expected: spec.expected,
         review_value: base.review_row[field],
         import_value: base.import_row[field],
         review_import_value: base.review_import_row[field],
         review_import_source_value: base.review_import_row["source_review_row"][field],
         missing_review: {review_path, review_path in missing_review_paths},
         legacy_review: Map.fetch!(legacy_reviews, spec),
         stale_import: {import_path, import_path in stale_import_paths},
         missing_review_import:
           {review_import_path, review_import_path in missing_review_import_paths}
       }}
    end)
  end

  defp error_paths(artifact) do
    case Orbital.Artifact.Catalog.validate(artifact) do
      {:error, %{"errors" => errors}} -> MapSet.new(errors, & &1["path"])
      {:ok, _report} -> MapSet.new()
    end
  end

  # A legacy review row (the field and its source risk fields stripped) must stay valid. Rows
  # that are legacy in several fields at once are validated together; when such a row is
  # rejected (stripping several fields from one risk does not always compose) the group is
  # halved until the rejected fields stand alone, so a field is only reported as failing, with
  # its own validator report, when it fails by itself.
  @legacy_group_size 16

  defp legacy_review_results(base, specs) do
    specs
    |> Enum.chunk_every(@legacy_group_size)
    |> Task.async_stream(&validate_legacy_group(base, &1), ordered: false, timeout: :infinity)
    |> Enum.reduce(%{}, fn {:ok, results}, acc -> Map.merge(acc, results) end)
  end

  defp validate_legacy_group(base, specs) do
    legacy_row =
      Enum.reduce(specs, base.review_row, fn spec, row ->
        legacy_risk_context_row(
          row,
          spec.field,
          elem(spec.identity, 0),
          elem(spec.identity, 1),
          spec.source_field,
          spec.legacy_mode
        )
      end)

    result =
      base.review_package
      |> put_in(["rows", Access.at(base.review_index)], legacy_row)
      |> Orbital.Artifact.Catalog.validate()

    case {result, specs} do
      {{:ok, _report}, _specs} ->
        Map.new(specs, &{&1, result})

      {{:error, _report}, [spec]} ->
        %{spec => result}

      {{:error, _report}, _specs} ->
        {left, right} = Enum.split(specs, div(length(specs), 2))
        Map.merge(validate_legacy_group(base, left), validate_legacy_group(base, right))
    end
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
