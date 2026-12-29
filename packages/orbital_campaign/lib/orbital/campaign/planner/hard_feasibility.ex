defmodule Orbital.Campaign.Planner.HardFeasibility do
  @moduledoc """
  Hard feasibility for campaign local search, from resource and downlink evidence.

  Each alternative must be routed by a trusted source-evidence registry to one
  `resource_state_trace.v1` and one downlink capacity artifact, and both must
  meet their declared thresholds. Implements
  `Orbital.Optimization.LocalSearch.Feasibility`.
  """

  @behaviour Orbital.Optimization.LocalSearch.Feasibility

  alias Orbital.Artifact.Contract, as: ArtifactContract
  alias Orbital.Resources.ResourceStateTrace
  alias Orbital.Link.DownlinkLinkBudget
  alias Orbital.CampaignEvidence.SourceEvidenceRegistry
  alias Orbital.Artifact.JsonSafety
  alias __MODULE__.Native

  @max_float 1.7976931348623157e308
  @config_fields ~w(mode evidence_registry candidates)
  @candidate_fields ~w(
    alternative_id resource_state_trace resource_threshold
    downlink_link_budget downlink_pass_capacity downlink_threshold
  )
  @resource_metric "minimum_battery_state_of_charge"
  @downlink_metrics %{
    "completion_fraction" => "greater_than_or_equal",
    "shortfall_mb" => "less_than_or_equal"
  }
  @model_limits [
    "caller_supplied_candidate_evidence_only",
    "caller_supplied_trusted_composition_registry_not_authentication",
    "no_registry_signature_or_authentication",
    "coordinated_registry_and_artifact_replacement_out_of_scope",
    "one_resource_state_trace_per_candidate",
    "one_downlink_link_budget_per_candidate",
    "registry_routes_candidate_parameters_to_exact_source_artifact_ids",
    "one_resource_state_threshold_per_candidate",
    "one_downlink_threshold_per_candidate",
    "resource_threshold_uses_semantically_validated_trace_states",
    "downlink_completion_uses_supported_volume_and_declared_required_volume",
    "no_cross_candidate_resource_allocation",
    "no_operational_calibration_or_network_truth",
    "no_schedule_mutation_or_post_ranking_repair",
    "no_solver_execution"
  ]

  def capabilities do
    %{
      mode: :hard,
      option: :feasibility,
      evaluation_contract: "candidate_feasibility.v1",
      outcome_contract: "local_search_recommendation_outcome.v1",
      evidence_registry_contract: SourceEvidenceRegistry.schema_contract(),
      evidence_registry_trust_boundary: SourceEvidenceRegistry.trust_boundary(),
      resource_metrics: [@resource_metric],
      downlink_metrics: @downlink_metrics |> Map.keys() |> Enum.sort(),
      evidence_sources: [
        "resource_state_trace.v1",
        "downlink_link_budget.v1",
        "downlink_pass_capacity.v1"
      ],
      model_limits: @model_limits
    }
  end

  @doc "Model limits of one candidate feasibility evaluation."
  def evaluation_model_limits, do: @model_limits

  def registry_summary(config),
    do: Map.take(config.registry, ["schema_contract", "id", "trust_boundary"])

  @impl true
  def mode, do: "hard"

  @impl true
  def model_limits(search_limits) do
    search_limits
    |> Enum.reject(&(&1 == "no_constraint_or_feasibility_evaluation_beyond_bounds"))
    |> Kernel.++(@model_limits)
    |> Enum.uniq()
  end

  @impl true
  def result_fields(config, selected, eligible_count, infeasible_count) do
    %{
      "source_evidence_registry" => registry_summary(config),
      "recommendation_outcome" => outcome(selected, eligible_count, infeasible_count)
    }
  end

  @impl true
  def assumptions(_config) do
    %{
      "hard_feasibility" =>
        "caller_supplied_trusted_composition_registry_and_typed_candidate_evidence",
      "registry_authentication" => "not_provided"
    }
  end

  def parameter_content_identity(parameters),
    do: SourceEvidenceRegistry.parameter_content_identity(parameters)

  @impl true
  def prepare(config, alternatives) do
    config = JsonSafety.normalize_input!(config, "hard_feasibility")

    unless is_map(config), do: raise(ArgumentError, "hard_feasibility must be a map")
    reject_unknown!(config, @config_fields, "hard_feasibility")

    unless config["mode"] == "hard",
      do: raise(ArgumentError, "hard_feasibility.mode must be :hard or \"hard\"")

    registry = SourceEvidenceRegistry.normalize!(config["evidence_registry"])
    rows = Map.get(config, "candidates", [])

    unless is_list(rows) and Enum.all?(rows, &is_map/1),
      do: raise(ArgumentError, "hard_feasibility candidates must be a list of maps")

    ids = Enum.map(rows, &candidate_id!/1)
    alternative_ids = MapSet.new(alternatives, & &1["id"])

    if duplicate?(ids),
      do: raise(ArgumentError, "hard_feasibility contains duplicate candidate evidence")

    case Enum.find(ids, &(not MapSet.member?(alternative_ids, &1))) do
      nil -> :ok
      id -> raise ArgumentError, "hard_feasibility identifies unknown alternative #{id}"
    end

    case Enum.find(Map.keys(registry["entries"]), &(not MapSet.member?(alternative_ids, &1))) do
      nil -> :ok
      id -> raise ArgumentError, "source evidence registry identifies unknown alternative #{id}"
    end

    %{
      registry: registry,
      registry_id: registry["id"],
      candidates: Map.new(rows, &{&1["alternative_id"], &1})
    }
  end

  @impl true
  def evaluate(alternative, config), do: hd(evaluate_batch([alternative], config))

  @impl true
  def evaluate_batch(alternatives, config) do
    prepared = Enum.map(alternatives, &bind_candidate(&1, config))
    results = Native.evaluate(Enum.map(prepared, &inputs/1))
    Enum.zip_with(prepared, results, &finish(&1, &2, config))
  end

  defp bind_candidate(alternative, config) do
    registry_entry = config.registry["entries"][alternative["id"]]
    candidate = config.candidates[alternative["id"]]

    case {registry_entry, candidate} do
      {nil, _candidate} ->
        evaluation(alternative, config, nil, nil, nil, nil, [], [
          block("missing_source_evidence_registry_entry")
        ])

      {registry_entry, nil} ->
        evaluation(alternative, config, registry_entry, nil, nil, nil, [], [
          block("missing_candidate_evidence")
        ])

      {registry_entry, candidate} ->
        reject_unknown!(candidate, @candidate_fields, "candidate evidence")

        parameter_blockers =
          if SourceEvidenceRegistry.parameter_content_identity(alternative["parameters"]) ==
               registry_entry["parameter_content_identity"],
             do: [],
             else: [block("parameter_content_identity_registry_mismatch")]

        {alternative, registry_entry, candidate, parameter_blockers,
         resource(candidate, registry_entry), downlink(candidate, registry_entry)}
    end
  end

  # Missing entries already have a complete evaluation. Keep their position.
  defp inputs(result) when is_map(result), do: {nil, nil}

  defp inputs({_, _, _, _, {_, soc, _, _}, {_, link, _, _}}) do
    {soc, if(match?({:resolved, _}, link), do: nil, else: link)}
  end

  defp finish(result, _, _) when is_map(result), do: result

  defp finish(
         {alternative, entry, candidate, parameter_blockers, resource, link},
         {soc, service},
         config
       ) do
    {resource_binding, _, resource_blockers, resource_id} = resource
    {link_binding, input, link_blockers, link_id} = link
    {resource_row, battery_failures} = resource_result(soc, candidate["resource_threshold"])

    service =
      case input do
        {:resolved, result} -> result
        _ -> service
      end

    {link_binding, link_row, link_blockers, link_id} =
      case service do
        error when error in [:overflow, :invalid] ->
          {nil, nil, [block("malformed_downlink_link_budget")], nil}

        nil ->
          {link_binding, nil, link_blockers, link_id}

        :domain ->
          {link_binding, nil, [block("downlink_threshold_out_of_domain")], link_id}

        {supported, actual, passed} ->
          threshold = candidate["downlink_threshold"]

          contract =
            if Map.has_key?(candidate, "downlink_pass_capacity"),
              do: "downlink_pass_capacity.v1",
              else: "downlink_link_budget.v1"

          {row, failures} =
            threshold_row("downlink_threshold", contract, threshold, actual, passed, %{
              "required_volume_mb" => threshold["required_volume_mb"],
              "supported_volume_mb" => supported
            })

          {link_binding, row, failures, link_id}
      end

    spacecraft_blockers =
      if resource_id && link_id && resource_id != link_id,
        do: [block("candidate_evidence_spacecraft_mismatch")],
        else: []

    spacecraft_id = if spacecraft_blockers == [], do: resource_id || link_id

    evaluation(
      alternative,
      config,
      entry,
      spacecraft_id,
      resource_binding,
      link_binding,
      List.wrap(resource_row) ++ List.wrap(link_row),
      parameter_blockers ++
        resource_blockers ++ battery_failures ++ link_blockers ++ spacecraft_blockers
    )
  end

  defp resource_result(nil, _), do: {nil, []}
  defp resource_result(:domain, _), do: {nil, [block("resource_threshold_out_of_domain")]}

  defp resource_result({actual, passed}, threshold) do
    threshold_row(
      "resource_state_threshold",
      "resource_state_trace.v1",
      threshold,
      actual,
      passed,
      %{}
    )
  end

  def outcome(selected, eligible_count, infeasible_count) do
    selected? = not is_nil(selected)

    %{
      "schema_contract" => "local_search_recommendation_outcome.v1",
      "mode" => "hard",
      "status" => if(selected?, do: "recommendable", else: "no_recommendable_alternative"),
      "selected_incumbent_id" => if(selected?, do: selected["id"], else: nil),
      "reason" =>
        if(selected?,
          do: "best_feasible_score_then_generation_order_then_id",
          else: "all_alternatives_infeasible"
        ),
      "eligible_count" => eligible_count,
      "infeasible_count" => infeasible_count
    }
  end

  defp resource(candidate, registry_entry) do
    trace = candidate["resource_state_trace"]
    expected_id = registry_entry["resource_state_trace_id"]
    binding = trace_binding(trace, expected_id)

    case ArtifactContract.validate(trace, ResourceStateTrace.TraceSpec,
           schema_contract: "resource_state_trace.v1"
         ) do
      {:error, _report} ->
        {binding, nil, [block("malformed_resource_state_trace")], nil}

      {:ok, _report} ->
        revision = get_in(trace, ["provenance", "caller", "resource_state_trace_revision"])

        blockers =
          if(trace["id"] == expected_id,
            do: [],
            else: [block("resource_state_trace_registry_identity_mismatch")]
          ) ++
            if(valid_revision?(revision),
              do: [],
              else: [block("resource_state_trace_revision_missing_or_malformed")]
            ) ++
            if(trace["status"] in ["clear", "limit_exceeded"],
              do: [],
              else: [block("resource_state_trace_not_evaluable")]
            )

        binding = %{
          "id" => trace["id"],
          "expected_id" => expected_id,
          "revision" => revision
        }

        if blockers == [] do
          {row, threshold_blockers} = resource_threshold(trace, candidate["resource_threshold"])
          {binding, row, threshold_blockers, trace["spacecraft_id"]}
        else
          {binding, nil, blockers, trace["spacecraft_id"]}
        end
    end
  rescue
    _error -> {nil, nil, [block("malformed_resource_state_trace")], nil}
  end

  defp downlink(candidate, registry_entry) do
    {budget, validator} =
      case Map.fetch(candidate, "downlink_pass_capacity") do
        {:ok, pass} -> {pass, Orbital.Link.PassCapacity}
        :error -> {candidate["downlink_link_budget"], DownlinkLinkBudget}
      end

    expected_id = registry_entry["downlink_link_budget_id"]
    binding = link_binding(budget, expected_id)

    case validator.validate_artifact(budget) do
      {:error, _detail} ->
        {binding, nil, [block("malformed_downlink_link_budget")], nil}

      :ok ->
        blockers =
          if budget["id"] == expected_id,
            do: [],
            else: [block("downlink_link_budget_registry_identity_mismatch")]

        spacecraft_id = get_in(budget, ["contact_binding", "spacecraft_id"])

        if blockers == [] do
          {row, threshold_blockers} = downlink_threshold(budget, candidate["downlink_threshold"])
          {binding, row, threshold_blockers, spacecraft_id}
        else
          {binding, nil, blockers, spacecraft_id}
        end
    end
  rescue
    _error -> {nil, nil, [block("malformed_downlink_link_budget")], nil}
  end

  defp resource_threshold(_trace, nil), do: {nil, [block("missing_resource_threshold")]}

  defp resource_threshold(trace, threshold) when is_map(threshold) do
    cond do
      Enum.any?(Map.keys(threshold), &(&1 not in ~w(metric operator threshold))) or
        threshold["metric"] != @resource_metric or
          threshold["operator"] != "greater_than_or_equal" ->
        {nil, [block("unsupported_resource_threshold")]}

      not finite?(threshold["threshold"]) ->
        {nil, [block("malformed_resource_threshold")]}

      true ->
        rows =
          Enum.map(trace["trace_rows"], fn row ->
            {soc(row["state_before"]), soc(row["state_after"])}
          end)

        {{soc(trace["initial_state"]), rows, soc(trace["final_state"]),
          :erlang.float(threshold["threshold"])}, []}
    end
  end

  defp resource_threshold(_trace, _threshold),
    do: {nil, [block("malformed_resource_threshold")]}

  defp downlink_threshold(_budget, nil), do: {nil, [block("missing_downlink_threshold")]}

  defp downlink_threshold(budget, threshold) when is_map(threshold) do
    metric = threshold["metric"]

    cond do
      Enum.any?(
        Map.keys(threshold),
        &(&1 not in ~w(metric operator threshold required_volume_mb))
      ) or Map.get(@downlink_metrics, metric) != threshold["operator"] ->
        {nil, [block("unsupported_downlink_threshold")]}

      not finite?(threshold["threshold"]) or not finite?(threshold["required_volume_mb"]) ->
        {nil, [block("malformed_downlink_threshold")]}

      not Map.has_key?(@downlink_metrics, metric) ->
        # An absent operator and unknown metric used to reach the rescued comparison.
        if threshold["required_volume_mb"] <= 0,
          do: {nil, [block("downlink_threshold_out_of_domain")]},
          else: {{:resolved, :invalid}, []}

      true ->
        bits? = budget["schema_contract"] == "downlink_pass_capacity.v1"

        value =
          if bits?, do: budget["supported_bits"], else: budget["derived"]["supported_volume_mb"]

        required = threshold["required_volume_mb"]
        limit = threshold["threshold"]
        completion? = metric == "completion_fraction"

        if wide?(value) or wide?(required) or wide?(limit) do
          {{:resolved, wide_result(budget, required, completion?, limit)}, []}
        else
          {{bits?, value, required, completion?, limit}, []}
        end
    end
  end

  defp downlink_threshold(_budget, _threshold),
    do: {nil, [block("malformed_downlink_threshold")]}

  defp soc(state), do: Map.fetch!(state, "battery_state_of_charge")

  # JSON accepts arbitrary integers. Preserve VM mixed comparisons, conversion
  # and exact integer subtraction outside the consecutive binary64 range.
  defp wide?(v), do: is_integer(v) and abs(v) > 9_007_199_254_740_992

  defp wide_result(_, q, completion?, limit)
       when q <= 0 or limit < 0 or (completion? and limit > 1), do: :domain

  defp wide_result(budget, q, completion?, limit) do
    supported = Orbital.Link.ContactCapacity.volume_mb(budget)

    if completion? do
      actual = min(supported / q, 1.0)
      {supported, actual, actual >= limit}
    else
      actual = max(q - supported, 0.0)
      {supported, actual, actual <= limit}
    end
  end

  defp threshold_row(type, contract, threshold, actual, passed, extras) do
    reason =
      if type == "resource_state_threshold",
        do: "resource_threshold_not_met",
        else: "downlink_threshold_not_met"

    row =
      Map.merge(extras, %{
        "type" => type,
        "source_contract" => contract,
        "metric" => threshold["metric"],
        "operator" => threshold["operator"],
        "actual" => actual,
        "threshold" => threshold["threshold"],
        "status" => if(passed, do: "pass", else: "fail")
      })

    blockers =
      if passed,
        do: [],
        else: [
          block(reason,
            metric: threshold["metric"],
            actual: actual,
            operator: threshold["operator"],
            threshold: threshold["threshold"]
          )
        ]

    {row, blockers}
  end

  defp evaluation(
         alternative,
         config,
         registry_entry,
         spacecraft_id,
         resource_binding,
         link_binding,
         rows,
         blockers
       ) do
    eligible = blockers == []

    %{
      "schema_contract" => "candidate_feasibility.v1",
      "mode" => "hard",
      "alternative_id" => alternative["id"],
      "parameter_revision" => registry_value(registry_entry, "parameter_revision"),
      "parameter_content_identity" =>
        registry_value(registry_entry, "parameter_content_identity"),
      "source_evidence_registry_id" => config.registry_id,
      "spacecraft_id" => spacecraft_id,
      "status" => if(eligible, do: "feasible", else: "infeasible"),
      "eligible" => eligible,
      "evidence_bindings" => %{
        "resource_state_trace" => resource_binding,
        "downlink_link_budget" => link_binding
      },
      "threshold_evaluations" => rows,
      "blocker_reasons" => blockers |> Enum.map(& &1["reason"]) |> Enum.uniq(),
      "blockers" => blockers,
      "model_limits" => @model_limits
    }
  end

  defp trace_binding(trace, expected_id) when is_map(trace),
    do: %{
      "id" => trace["id"],
      "expected_id" => expected_id,
      "revision" => get_in(trace, ["provenance", "caller", "resource_state_trace_revision"])
    }

  defp trace_binding(_trace, expected_id), do: %{"id" => nil, "expected_id" => expected_id}

  defp link_binding(budget, expected_id) when is_map(budget),
    do: %{
      "id" => budget["id"],
      "expected_id" => expected_id,
      "revision" =>
        if(budget["schema_contract"] == "downlink_pass_capacity.v1",
          do: budget["id"],
          else: get_in(budget, ["provenance", "source_revision"])
        )
    }

  defp link_binding(_budget, expected_id), do: %{"id" => nil, "expected_id" => expected_id}

  defp registry_value(nil, _field), do: nil
  defp registry_value(registry_entry, field), do: registry_entry[field]

  defp valid_revision?(value),
    do: is_binary(value) and Orbital.Artifact.StableIdValidation.valid?(value)

  defp block(reason, fields \\ []) do
    Map.new([
      {"reason", reason}
      | Enum.map(fields, fn {key, value} -> {Atom.to_string(key), value} end)
    ])
  end

  defp candidate_id!(row) do
    case row["alternative_id"] do
      id when is_binary(id) and id != "" -> id
      _id -> raise ArgumentError, "candidate evidence must identify an alternative"
    end
  end

  defp reject_unknown!(map, allowed, label) do
    case Enum.find(Map.keys(map), &(&1 not in allowed)) do
      nil -> :ok
      field -> raise ArgumentError, "#{label} contains unsupported field #{field}"
    end
  end

  defp finite?(value) when is_number(value),
    do: value == value and value <= @max_float and value >= -@max_float

  defp finite?(_value), do: false
  defp duplicate?(values), do: length(values) != length(Enum.uniq(values))
end
