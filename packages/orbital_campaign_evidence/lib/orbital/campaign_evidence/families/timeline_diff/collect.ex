defmodule Orbital.CampaignEvidence.Families.TimelineDiff.Collect do
  @moduledoc """
  Timeline diff reports (`timeline_diff_report.v2`), the diff summaries that are preserved as
  reports, and the diff reports rebuilt from the applications of timeline transition application
  reports. A result artifact's trust boundary becomes the report's own `trust_boundary`.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Aggregate
  alias Orbital.Lineage.Collect, as: Engine
  alias Orbital.Lineage.Profile
  alias Orbital.CampaignEvidence.Families.Collect
  alias Orbital.CampaignEvidence.Families.TimelineTransitionApplication

  @summary "timeline_diff_summary.v1"
  @review %{type: "timeline_diff_review", action: "review_timeline_diff"}
  @review_row_paths %{
    "operator_review_package" => "rows",
    "scheduler_handoff_manifest" => "rows.source_review_row"
  }
  @row_defaults ~w(diff_status timeline_id source_activity_id replacement_activity_id
                   source_activity_type replacement_activity_type source_activity_context
                   replacement_activity_context)

  @doc "The collect declaration of the family (see `Orbital.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["timeline_diff_report", "timeline_diff_summary"])
    nested = Collect.keys(["timeline_diff_summary", "timeline_diff_report"])
    application_keys = Collect.keys(["timeline_transition_application_report"])

    refresh = %{
      direct: keys,
      artifact_fields: [:artifact_as_is | nested],
      inherit: &top_level_trust_boundary/2,
      rules: [
        {:as_summary,
         {:all,
          [
            {:list, ["review_rows"]},
            [
              {:field_in, "model", ["artifact_only_timeline_diff_summary"]},
              {:contract, [nil, @summary]}
            ]
          ]}, &Map.put(&1, "rows", Map.get(&1, "review_rows", []))},
        {:report,
         [
           {:all,
            [
              {:list, ["rows"]},
              [
                {:contract, [nil, "timeline_diff_report.v2", @summary]},
                {:field_in, "source_summary_schema_contract", [@summary]}
              ]
            ]}
         ]}
      ],
      also: [
        %{
          direct: application_keys,
          artifact_fields: [:artifact, "timeline_transition_application_report"],
          inherit: fn report, _artifact -> report end,
          entries: &application_entries/2
        }
      ],
      build_order: :direct_first,
      review: &review_report/4
    }

    %{
      refresh: refresh,
      planner: %{keys: Enum.take(keys, 2), order: :key_major, report_keys: keys}
    }
  end

  defp top_level_trust_boundary(report, artifact) when is_map(report) do
    report = Encoding.encode_value(report)

    case artifact |> Encoding.encode_value() |> Profile.trust_boundary() do
      nil -> report
      trust_boundary -> Map.put_new(report, "trust_boundary", trust_boundary)
    end
  end

  defp top_level_trust_boundary(report, _artifact), do: report

  defp application_entries(path, value),
    do:
      Orbital.CampaignEvidence.Families.TimelineTransitionApplication.Collect.timeline_diff_entries(
        path,
        value,
        &row/1
      )

  ## Review rows

  defp review_report(kind, matcher, path, container) do
    container = Encoding.encode_value(container)

    rows =
      container
      |> Engine.matching_rows(matcher, @review)
      |> Enum.map(&row/1)
      |> Enum.reject(&is_nil/1)

    row_path = Map.fetch!(@review_row_paths, kind)
    application? = Enum.any?(rows, &Map.has_key?(&1, "source_timeline_application"))

    suffix =
      if application?,
        do: "#{row_path}.source_timeline_application",
        else: "rows.source_timeline_diff"

    if rows != [] do
      {"#{path}.#{suffix}",
       Engine.with_provenance(report_fields("#{kind}.#{suffix}", rows), container)}
    end
  end

  defp report_fields(source, rows) do
    %{
      "schema_contract" => "timeline_diff_report.v2",
      "source" => source,
      "rows" => rows,
      "row_count" => length(rows),
      "diff_status_counts" => counts(rows, "diff_status"),
      "duplicate_timeline_identity_count" =>
        Enum.count(
          rows,
          &Orbital.CampaignEvidence.Families.TimelineTransitionApplication.Collect.duplicate_timeline_identity_row?/1
        ),
      "duplicate_timeline_identity_scope_counts" =>
        counts(rows, "duplicate_timeline_identity_scope"),
      "required_operator_action_counts" => counts(rows, "required_operator_action")
    }
  end

  defp counts(rows, field), do: rows |> Enum.map(&Map.get(&1, field)) |> Aggregate.frequencies()

  defp row(%{} = row) do
    application =
      row
      |> Orbital.CampaignEvidence.Families.TimelineTransitionApplication.Collect.source_application()
      |> Encoding.encode_value()

    embedded =
      Enum.find_value(
        [
          row["source_timeline_diff"],
          get_in(row, ["source_review_row", "source_timeline_diff"]),
          application["source_timeline_diff"]
        ],
        %{},
        &if(is_map(&1), do: Encoding.encode_value(&1))
      )

    row
    |> Map.drop([
      "source_review_row",
      "source_timeline_application",
      "source_timeline_transition_application"
    ])
    |> Map.merge(embedded)
    |> Map.merge(Map.drop(application, ["source_timeline_diff"]))
    |> then(
      &if(map_size(application) == 0,
        do: &1,
        else: Map.put(&1, "source_timeline_application", application)
      )
    )
    |> then(fn merged -> Enum.reduce(@row_defaults, merged, &Map.put_new(&2, &1, row[&1])) end)
    |> Encoding.compact_map()
    |> then(&if(is_binary(Map.get(&1, "diff_status")), do: &1))
  end

  defp row(_row), do: nil
end
