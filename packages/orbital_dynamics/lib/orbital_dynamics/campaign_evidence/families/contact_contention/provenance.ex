defmodule OrbitalDynamics.CampaignEvidence.Families.ContactContention.Provenance do
  @moduledoc """
  The provenance stage of the family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  alias Orbital.Lineage.Project
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactContention.Correlation

  @identity [
    {"contract", :field},
    {"count", :identity_count},
    {"row_count", :identity_count},
    {"paths", :identity_field}
  ]
  @counts [{"conflict_group_count", :count}, {"invalid_contact_input_count", :count}]
  # {summary field, merge operation}, merged across the reports, then correlated.
  @raw [
    {"invalid_contact_input_ids", :merge_string_lists},
    {"required_operator_action_counts", :merge_count_maps},
    {"resource_scope_counts", :merge_count_maps},
    {"contact_contention_ground_station_counts", :merge_count_maps},
    {"contact_contention_contact_id_counts", :merge_count_maps},
    {"direction_counts", :merge_count_maps},
    {"contact_ids_by_direction", :merge_string_list_maps}
  ]
  # {output suffix, correlated field}
  @correlated [
    {"invalid_contact_input_ids", "invalid_contact_input_ids"},
    {"required_operator_action_counts", "required_operator_action_counts"},
    {"resource_scope_counts", "resource_scope_counts"},
    {"ground_station_counts", "contact_contention_ground_station_counts"},
    {"contact_id_counts", "contact_contention_contact_id_counts"},
    {"direction_counts", "direction_counts"},
    {"contact_ids_by_direction", "contact_ids_by_direction"},
    {"direction_routing", "direction_routing"}
  ]

  # Correlated count maps, which default to `%{}` in the replay summary.
  @map_fields ~w(
    resource_scope_counts contact_contention_ground_station_counts
    contact_contention_contact_id_counts required_operator_action_counts direction_counts
    contact_ids_by_direction direction_routing
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "contact_contention_report",
      name: "contact_contention",
      replay: %{
        contract: "contact_contention_report.v1",
        assumptions: ["contact_allocation", "candidate_selection", :import_approval],
        steps: [{:merge, &fields/1}],
        flags: [
          {"branch_local_contact_contention_pressure",
           [
             {:positive_sum, ["conflict_group_count", "invalid_contact_input_count"]},
             {:nonempty_list, "invalid_contact_input_ids"},
             {:any_nonempty_map, @map_fields}
           ]},
          {"branch_local_contact_contention_conflict_pressure",
           [{:positive, "conflict_group_count"}]},
          {"branch_local_invalid_contact_input_pressure",
           [
             {:positive, "invalid_contact_input_count"},
             {:nonempty_list, "invalid_contact_input_ids"}
           ]},
          {"branch_local_contact_contention_review_pressure",
           [{:nonempty_map, "required_operator_action_counts"}]}
        ]
      },
      projection: %{
        prefix: "source_report_contact_contention_",
        branch: true,
        flags: [
          "branch_local_contact_contention_pressure",
          {"branch_local_conflict_pressure", "branch_local_contact_contention_conflict_pressure"},
          "branch_local_invalid_contact_input_pressure",
          {"branch_local_review_pressure", "branch_local_contact_contention_review_pressure"}
        ],
        groups: [
          %{steps: [{:project, @identity ++ @counts}]},
          # The merged raw values, correlated against the counts.
          %{
            steps: [{:project, @counts ++ @raw}, {:acc, &correlated_fields/1}],
            select: Enum.map(@correlated, &elem(&1, 0))
          }
        ]
      }
    }
  end

  defp fields(summary) do
    conflict_group_count = Project.integer(summary, "conflict_group_count")
    invalid_contact_input_count = Project.integer(summary, "invalid_contact_input_count")
    correlated = correlate(conflict_group_count, invalid_contact_input_count, summary)

    Map.new(@map_fields, &{&1, Map.fetch!(correlated, &1) || %{}})
    |> Map.merge(%{
      "conflict_group_count" => conflict_group_count,
      "invalid_contact_input_count" => invalid_contact_input_count,
      "invalid_contact_input_ids" => Map.fetch!(correlated, "invalid_contact_input_ids")
    })
  end

  # The merged raw fields of the source reports, correlated, under their output names.
  defp correlated_fields(fields) do
    correlated =
      correlate(fields["conflict_group_count"], fields["invalid_contact_input_count"], fields)

    Map.new(@correlated, fn {suffix, field} -> {suffix, correlated[field]} end)
  end

  # Correlates raw contention values (keyed by summary field) against the conflict group and
  # invalid input counts. Uncorrelated or empty values are `nil`.
  defp correlate(conflict_group_count, invalid_contact_input_count, raw) do
    resource_scope_counts =
      Correlation.resource_scope_counts(
        conflict_group_count,
        Map.get(raw, "resource_scope_counts")
      )

    direction_counts = Correlation.direction_counts_or_nil(Map.get(raw, "direction_counts"))
    raw_contact_ids_by_direction = Map.get(raw, "contact_ids_by_direction")

    contact_id_counts =
      Correlation.contact_id_counts(
        direction_counts,
        raw_contact_ids_by_direction,
        Map.get(raw, "contact_contention_contact_id_counts")
      )

    contact_ids_by_direction =
      Correlation.contact_ids_by_direction(
        direction_counts,
        raw_contact_ids_by_direction,
        contact_id_counts
      )

    %{
      "invalid_contact_input_ids" =>
        Correlation.invalid_input_ids(
          invalid_contact_input_count,
          Map.get(raw, "invalid_contact_input_ids")
        ),
      "resource_scope_counts" => resource_scope_counts,
      "contact_contention_ground_station_counts" =>
        Correlation.ground_station_counts(
          resource_scope_counts,
          Map.get(raw, "contact_contention_ground_station_counts")
        ),
      "contact_contention_contact_id_counts" => contact_id_counts,
      "required_operator_action_counts" =>
        Correlation.required_operator_action_counts(
          conflict_group_count,
          invalid_contact_input_count,
          Map.get(raw, "required_operator_action_counts")
        ),
      "direction_counts" => direction_counts,
      "contact_ids_by_direction" => contact_ids_by_direction,
      "direction_routing" =>
        Correlation.route_map(
          Correlation.positive_counts(direction_counts),
          contact_ids_by_direction
        )
    }
  end
end
