defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineTransitionApplication.Provenance do
  @moduledoc """
  The provenance stage of the timeline transition application family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  alias Orbital.Artifact.Encoding

  @counts ~w(
    selected_activity_count selected_timeline_integrity_review_count
    selected_timeline_integrity_issue_count review_required_count preserved_source_count
    recorded_replacement_count withheld_review_count duplicate_timeline_identity_count
    duplicate_source_timeline_identity_count duplicate_replacement_timeline_identity_count
  )
  @duplicate_counts ~w(
    duplicate_timeline_identity_count duplicate_source_timeline_identity_count
    duplicate_replacement_timeline_identity_count
  )
  @maps ~w(
    selected_timeline_integrity_issue_type_counts selected_activity_id_counts
    review_activity_id_counts application_status_counts transition_decision_counts
    required_operator_action_counts duplicate_timeline_identity_scope_counts
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "timeline_transition_application_report",
      name: "timeline_transition_application",
      replay: %{
        contract: "timeline_transition_application_report.v1",
        assumptions: [
          "timeline_application",
          "timeline_mutation",
          "candidate_selection",
          :import_approval
        ],
        steps: [
          {:copy,
           [{"source_application_count", :integer, "application_count"}] ++
             Enum.map(@counts, &{&1, :integer}) ++ Enum.map(@maps, &{&1, :map})},
          {:fun,
           fn summary, _fields -> %{"source_report_row_count" => source_row_count(summary)} end}
        ],
        flags: [
          {:selected_activity,
           [
             {:positive, "selected_activity_count"},
             {:nonempty_map, "selected_activity_id_counts"}
           ]},
          {:selected_integrity,
           [
             {:positive_sum,
              [
                "selected_timeline_integrity_review_count",
                "selected_timeline_integrity_issue_count"
              ]},
             {:nonempty_map, "selected_timeline_integrity_issue_type_counts"}
           ]},
          {:operator_review, [{:map_except, "required_operator_action_counts", ["none"]}]},
          {:review_required,
           [
             {:positive_sum, ["review_required_count", "withheld_review_count"]},
             {:flag, :operator_review},
             {:nonempty_map, "review_activity_id_counts"},
             {:flag, :selected_integrity}
           ]},
          {:preserved,
           [{:positive_sum, ["preserved_source_count", "recorded_replacement_count"]}]},
          {:duplicate,
           [
             {:positive_sum, @duplicate_counts},
             {:nonempty_map, "duplicate_timeline_identity_scope_counts"}
           ]},
          {:evidence,
           [
             {:positive, "source_application_count"},
             {:any_nonempty_map, ["application_status_counts", "transition_decision_counts"]}
           ]},
          {"branch_local_timeline_transition_application_pressure",
           [
             {:flag, :evidence},
             {:flag, :selected_activity},
             {:flag, :review_required},
             {:flag, :preserved},
             {:flag, :duplicate}
           ]},
          {"branch_local_selected_activity_pressure", [{:flag, :selected_activity}]},
          {"branch_local_selected_integrity_pressure", [{:flag, :selected_integrity}]},
          {"branch_local_review_required_pressure", [{:flag, :review_required}]},
          {"branch_local_preserved_transition_pressure", [{:flag, :preserved}]},
          {"branch_local_duplicate_identity_pressure", [{:flag, :duplicate}]},
          {"branch_local_operator_review_pressure", [{:flag, :operator_review}]}
        ]
      },
      projection: %{
        prefix: "source_report_timeline_transition_application_",
        identity: true,
        flags: ~w(
          branch_local_timeline_transition_application_pressure
          branch_local_selected_activity_pressure branch_local_review_required_pressure
          branch_local_preserved_transition_pressure branch_local_duplicate_identity_pressure
          branch_local_operator_review_pressure
        ),
        fields:
          [{"application_count", :count}] ++
            Enum.map(
              ~w(selected_activity_count review_required_count preserved_source_count
                 recorded_replacement_count withheld_review_count) ++ @duplicate_counts,
              &{&1, :count}
            ) ++
            [
              {"selected_activity_id_counts", :merge_count_maps},
              {"review_activity_id_counts", :merge_count_maps},
              {"status_counts", :merge_count_maps, "application_status_counts"},
              {"decision_counts", :merge_count_maps, "transition_decision_counts"},
              {"required_operator_action_counts", :merge_count_maps},
              {"duplicate_timeline_identity_scope_counts", :merge_count_maps}
            ]
      }
    }
  end

  # The report rows when the summary lists its applications, else the first positive count.
  defp source_row_count(summary) do
    if summary_source?(summary) do
      first_count(summary, ["source_report_row_count", "row_count", "application_count"])
    else
      case Map.get(summary, "applications", []) do
        rows when is_list(rows) and rows != [] -> length(rows)
        _rows -> first_count(summary, ["row_count", "application_count"])
      end
    end
  end

  defp first_count(summary, fields) do
    Enum.find_value(fields, 0, fn field ->
      case Encoding.numeric_or_nil(Map.get(summary, field)) do
        value when is_number(value) and value > 0 -> ceil(value)
        value when is_number(value) -> 0
        _value -> nil
      end
    end)
  end

  defp summary_source?(%{} = summary),
    do:
      (Map.get(summary, "source_summary_schema_contract") || Map.get(summary, "schema_contract")) ==
        "timeline_transition_application_summary.v1"
end
