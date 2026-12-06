defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineTransitionApplication.Collect do
  @moduledoc """
  Timeline transition application reports (`timeline_transition_application_report.v1`) and
  the application summaries that are preserved as reports. The timeline diff family rebuilds
  diff reports from their applications (`timeline_diff_entries/3`).
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Aggregate
  alias Orbital.Lineage.Collect, as: Engine
  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @summary "timeline_transition_application_summary.v1"
  @review %{type: "timeline_diff_review", action: "review_timeline_diff"}
  @review_row_paths %{
    "operator_review_package" => "rows",
    "scheduler_handoff_manifest" => "rows.source_review_row"
  }

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    report_keys = Collect.keys(["timeline_transition_application_report"])
    summary_keys = Collect.keys(["timeline_transition_application_summary"])

    %{
      refresh: %{
        direct: {:groups, [report_keys, summary_keys]},
        artifact_fields: [:artifact_as_is | summary_keys ++ report_keys],
        build_order: :direct_first,
        rules: [
          {:as_summary,
           {:all,
            [
              {:list, ["review_applications"]},
              [
                {:field_in, "model", ["artifact_only_timeline_transition_application_summary"]},
                {:contract, [nil, @summary]}
              ]
            ]}, &Map.put(&1, "applications", Map.get(&1, "review_applications", []))},
          {:report,
           [
             {:all,
              [
                {:list, ["applications"]},
                [
                  {:contract, [nil, "timeline_transition_application_report.v1", @summary]},
                  {:field_in, "source_summary_schema_contract", [@summary]}
                ]
              ]}
           ]}
        ],
        review: &review_report/4
      },
      planner: %{
        keys: report_keys,
        report_keys: report_keys,
        summary_keys: summary_keys,
        suffix: ".applications",
        order: :key_major
      }
    }
  end

  @doc "The application a timeline diff review or import row embeds (`%{}` without one)."
  def source_application(%{} = row) do
    Enum.find_value(
      [
        row["source_timeline_application"],
        row["source_timeline_transition_application"],
        get_in(row, ["source_review_row", "source_timeline_application"]),
        get_in(row, ["source_review_row", "source_timeline_transition_application"])
      ],
      %{},
      &if(is_map(&1), do: &1)
    )
  end

  @doc "Whether a row or application records a duplicate timeline identity."
  def duplicate_timeline_identity_row?(row) do
    row["timeline_identity_collision"] == true or
      row["duplicate_timeline_identity_scope"] in [
        "source",
        "replacement",
        "source_and_replacement"
      ]
  end

  @doc """
  The timeline diff reports rebuilt from the applications of a transition application report:
  each application becomes a row through `row_builder`.
  """
  def timeline_diff_entries(path, value, row_builder) do
    Engine.entries(path, value, fn entry_path, entry_value ->
      report = Encoding.encode_value(entry_value)

      rows =
        report
        |> Map.get("applications", [])
        |> Enum.map(&Encoding.encode_value/1)
        |> Enum.map(row_builder)
        |> Enum.reject(&is_nil/1)

      if rows != [] do
        source = "timeline_transition_application_report.applications.source_timeline_diff"

        {"#{entry_path}.applications.source_timeline_diff",
         Engine.with_provenance(
           %{
             "schema_contract" => "timeline_diff_report.v1",
             "model" => "preserved_timeline_diff_rows",
             "source" => source,
             "rows" => rows,
             "row_count" => length(rows),
             "diff_status_counts" => counts(rows, "diff_status"),
             "required_operator_action_counts" => counts(rows, "required_operator_action")
           },
           report
         )}
      end
    end)
  end

  ## Review rows

  defp review_report(kind, matcher, path, container) do
    container = Encoding.encode_value(container)
    rows = Engine.matching_rows(container, matcher, @review)
    row_path = Map.fetch!(@review_row_paths, kind)

    applications =
      rows
      |> Enum.map(&Encoding.encode_value(source_application(&1)))
      |> Enum.reject(&(map_size(&1) == 0))

    suffix =
      if Enum.any?(rows, &transition_alias_row?/1),
        do: "#{row_path}.source_timeline_transition_application",
        else: "#{row_path}.source_timeline_application"

    if applications != [] do
      {"#{path}.#{suffix}",
       Engine.with_provenance(report_fields("#{kind}.#{suffix}", applications), container)}
    end
  end

  defp transition_alias_row?(row) do
    is_map(row["source_timeline_transition_application"]) or
      is_map(get_in(row, ["source_review_row", "source_timeline_transition_application"]))
  end

  defp report_fields(source, applications) do
    %{
      "schema_contract" => "timeline_transition_application_report.v1",
      "model" => "preserved_timeline_transition_application_rows",
      "source" => source,
      "applications" => applications,
      "application_count" => length(applications),
      "selected_activity_count" =>
        Enum.count(
          applications,
          &(is_map(&1["selected_activity"]) or &1["selected_activity_source"] not in [nil, ""])
        ),
      "review_required_count" =>
        Enum.count(applications, &(&1["requires_operator_review"] == true)),
      "preserved_source_count" => status_count(applications, "source_preserved_pending_review"),
      "recorded_replacement_count" => status_count(applications, "replacement_recorded"),
      "withheld_review_count" => status_count(applications, "operator_review_required"),
      "duplicate_timeline_identity_count" =>
        Enum.count(applications, &duplicate_timeline_identity_row?/1),
      "duplicate_source_timeline_identity_count" => scope_count(applications, "source"),
      "duplicate_replacement_timeline_identity_count" => scope_count(applications, "replacement"),
      "application_status_counts" => counts(applications, "application_status"),
      "transition_decision_counts" => counts(applications, "transition_decision"),
      "required_operator_action_counts" => counts(applications, "required_operator_action"),
      "duplicate_timeline_identity_scope_counts" =>
        counts(applications, "duplicate_timeline_identity_scope")
    }
  end

  defp status_count(applications, status),
    do: Enum.count(applications, &(&1["application_status"] == status))

  defp scope_count(applications, scope) do
    Enum.count(applications, fn application ->
      case application["duplicate_timeline_identity_scope"] do
        ^scope -> true
        "source_and_replacement" -> true
        _scope -> false
      end
    end)
  end

  defp counts(rows, field), do: rows |> Enum.map(&Map.get(&1, field)) |> Aggregate.frequencies()
end
