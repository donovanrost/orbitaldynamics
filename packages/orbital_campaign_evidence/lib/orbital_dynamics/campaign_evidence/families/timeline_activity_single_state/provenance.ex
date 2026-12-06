defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivitySingleState.Provenance do
  @moduledoc """
  The provenance stage of the single-state timeline activity families (status state and approval
  state): both are views of the timeline activity state reports that carry one state contract, so
  they share this declaration builder (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).

  `declaration/1` takes `%{id:, family:, contract:, source_model:, application_boundary:}`.
  """

  alias Orbital.Lineage.Project
  alias OrbitalDynamics.CampaignEvidence.Families.Collect
  alias OrbitalDynamics.CampaignEvidence.Families.Provenance

  alias OrbitalDynamics.CampaignEvidence.Families.Summary, as: FamilySummary

  @counts ~w(review_required_count invalid_activity_input_count)
  # Category counts that are state evidence for the family's pressure.
  @evidence_maps ~w(
    invalid_activity_input_reason_counts transition_decision_counts import_action_counts
    planned_status_category_counts realized_status_category_counts
    planned_approval_category_counts realized_approval_category_counts
    status_transition_category_counts approval_transition_category_counts
  )
  @routing_maps ~w(activity_id_counts timeline_id_counts review_activity_id_counts)
  @maps @evidence_maps ++ @routing_maps ++ ~w(required_operator_action_counts)
  @source_maps ~w(source_summary_model_counts source_summary_schema_contract_counts)

  @doc "The provenance declaration of the family `config` describes."
  def declaration(%{family: family} = config) do
    pressure = "branch_local_#{family}_pressure"

    %{
      key: family,
      name: family,
      input_fun: &replay_input(&1, config),
      replay: %{
        contract: nil,
        assumptions: [
          "timeline_mutation",
          config.application_boundary,
          "candidate_selection",
          :import_approval,
          "command_execution"
        ],
        steps: [
          {:copy,
           Enum.map(@counts, &{&1, :integer}) ++
             Enum.map(@source_maps, &{&1, :nonempty_map}) ++
             Enum.map(@maps, &{&1, :map}) ++
             [{"invalid_activity_input_reasons", :list}, {"action_routing", :strict_map}]}
        ],
        flags: [
          {:review,
           [
             {:positive, "review_required_count"},
             {:map_key_prefix, "required_operator_action_counts", "review"},
             {:nonempty_map, "review_activity_id_counts"}
           ]},
          {:routing, [{:any_nonempty_map, @routing_maps ++ ["action_routing"]}]},
          {pressure,
           [
             {:positive_sum, ["source_report_row_count", "invalid_activity_input_count"]},
             {:any_nonempty_map, @evidence_maps},
             {:flag, :review},
             {:flag, :routing}
           ]},
          {"branch_local_#{family}_review_pressure", [{:flag, :review}]},
          {"branch_local_#{family}_action_pressure", [{:nonempty_map, "action_routing"}]},
          {"branch_local_#{family}_routing_pressure", [{:flag, :routing}]}
        ]
      },
      fields_fun: &fields(&1, &2, config)
    }
  end

  # The family's state summary to replay, its source and its scope.
  defp replay_input(refresh, config) do
    {summary, branch?} = replay_summary(refresh, config)
    family = config.family

    if branch? do
      {summary,
       "candidate_refresh.candidate_source.candidate_refresh_request_source_report_summary.#{family}",
       "#{family}_candidate_source_report_summary_only"}
    else
      {summary, "candidate_refresh.source_report_provenance.#{family}",
       "#{family}_source_report_provenance_only"}
    end
  end

  defp replay_summary(refresh, config) do
    case direct_summary(refresh, config) do
      nil -> source_report_summary(refresh, config) || {%{}, false}
      summary -> {summary, false}
    end
  end

  defp source_report_summary(refresh, config) do
    case matching_contract(Provenance.branch_summary(refresh, "timeline_activity_state"), config) do
      nil ->
        refresh
        |> Provenance.source_reports()
        |> Map.get("timeline_activity_state")
        |> matching_contract(config)
        |> case do
          nil -> nil
          summary -> {summary, false}
        end

      branch ->
        {branch, true}
    end
  end

  # The summary of the timeline activity states of this contract that the refresh carries
  # directly, else the state summary of the source reports when it is of this contract.
  defp selected_summary(refresh, source_reports, config),
    do:
      direct_summary(refresh, config) ||
        matching_contract(Map.get(source_reports, "timeline_activity_state"), config)

  defp direct_summary(refresh, %{contract: contract, source_model: source_model}) do
    :timeline_activity_state
    |> Collect.refresh_reports(refresh)
    |> Enum.filter(fn {_path, state} ->
      Map.get(state, "schema_contract") == contract or Map.get(state, "model") == source_model
    end)
    |> then(fn
      [] -> nil
      sources -> FamilySummary.report_input_summary(:timeline_activity_state, sources)
    end)
  end

  defp matching_contract(summary, %{contract: contract}) do
    contract_counts = Map.get(summary || %{}, "source_summary_schema_contract_counts", %{})

    cond do
      Map.get(summary || %{}, "contract") == contract -> summary
      map_size(contract_counts) == 1 and Map.has_key?(contract_counts, contract) -> summary
      true -> nil
    end
  end

  # The fields projected from the selected summary (its flags are those of its replay).
  defp fields(refresh, source_reports, %{id: id, family: family} = config) do
    summary = selected_summary(refresh, source_reports, config) || %{}
    replay = Provenance.summary(id, summary, "", "")

    %{
      "contract" => contract(summary),
      "count" => Project.integer(summary, "count"),
      "row_count" => Project.integer(summary, "row_count"),
      "paths" => Map.get(summary, "paths", [])
    }
    |> Map.merge(
      Project.copy(
        summary,
        Enum.map(@counts, &{&1, :integer}) ++
          Enum.map(@source_maps ++ @maps, &{&1, :map}) ++
          [{"invalid_activity_input_reasons", :list}, {"action_routing", :map}]
      )
    )
    |> Map.merge(
      Map.new(
        [
          {"branch_local_#{family}_pressure", "branch_local_#{family}_pressure"},
          {"branch_local_review_pressure", "branch_local_#{family}_review_pressure"},
          {"branch_local_action_pressure", "branch_local_#{family}_action_pressure"},
          {"branch_local_routing_pressure", "branch_local_#{family}_routing_pressure"}
        ],
        fn {suffix, field} -> {suffix, Map.get(replay, field)} end
      )
    )
    |> Map.new(fn {field, value} -> {"source_report_#{family}_#{field}", value} end)
  end

  defp contract(%{} = summary) when map_size(summary) > 0 do
    case Map.get(summary, "contract") do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  defp contract(_summary), do: nil
end
