defmodule Orbital.Replanning.Contracts.CampaignRepairSourceTimelineTransitionApplicationSummaryHandoffContracts do
  @moduledoc false

  import Orbital.Replanning.Contracts.CampaignRepairHandoffValidation,
    only: [
      indexed_rows: 2,
      row_source: 1,
      validate_equal: 5,
      validate_source_copies: 6,
      validate_source_identities: 6
    ]

  @repair_source_prefix "campaign_repair.source_timeline_transition_application_summary"
  @repair_source @repair_source_prefix <> ".review_applications"

  def validate(issues, artifact) when is_map(artifact) do
    summary = source_summary(artifact)
    source_rows = review_required_applications(summary)
    expected_sources = List.duplicate(@repair_source, length(source_rows))
    summary_copies = List.duplicate(summary, length(source_rows))

    issues
    |> validate_operator_review_handoff(
      artifact,
      source_rows,
      summary_copies,
      expected_sources
    )
    |> validate_scheduler_handoff_fields(
      artifact,
      source_rows,
      summary_copies,
      expected_sources
    )
  end

  def validate(issues, _artifact), do: issues

  defp source_summary(%{"source_timeline_transition_application_summary" => %{} = summary}),
    do: summary

  defp source_summary(_artifact), do: %{}

  defp validate_operator_review_handoff(
         issues,
         %{"operator_review_package" => %{} = package},
         source_rows,
         summary_copies,
         expected_sources
       ) do
    review_rows =
      indexed_rows(
        Map.get(package, "rows"),
        &operator_application_row?/1
      )

    issues
    |> validate_equal(
      "$.operator_review_package.rows",
      length(review_rows),
      length(source_rows),
      "must contain one Repair source timeline transition-application-summary review row per eligible enclosing review application"
    )
    |> validate_source_identities(
      "$.operator_review_package.rows",
      review_rows,
      expected_sources,
      [["source"]],
      "must match the enclosing Repair source timeline transition-application-summary source"
    )
    |> validate_source_copies(
      "$.operator_review_package.rows",
      review_rows,
      source_rows,
      [["source_timeline_application"]],
      "must match the corresponding eligible enclosing Repair summary review application"
    )
    |> validate_source_copies(
      "$.operator_review_package.rows",
      review_rows,
      summary_copies,
      [["source_timeline_transition_application_summary"]],
      "must match the complete enclosing Repair source timeline transition-application summary"
    )
  end

  defp validate_operator_review_handoff(
         issues,
         _artifact,
         _source_rows,
         _summary_copies,
         _sources
       ),
       do: issues

  defp validate_scheduler_handoff_fields(
         issues,
         %{"scheduler_handoff_manifest" => %{} = manifest},
         source_rows,
         summary_copies,
         expected_sources
       ) do
    import_rows =
      indexed_rows(
        Map.get(manifest, "rows"),
        &scheduler_handoff_application_row?/1
      )

    issues
    |> validate_equal(
      "$.scheduler_handoff_manifest.rows",
      length(import_rows),
      length(source_rows),
      "must contain one Repair source timeline transition-application-summary import row per eligible enclosing review application"
    )
    |> validate_source_identities(
      "$.scheduler_handoff_manifest.rows",
      import_rows,
      expected_sources,
      [["source"], ["source_review_row", "source"]],
      "must match the enclosing Repair source timeline transition-application-summary source"
    )
    |> validate_source_copies(
      "$.scheduler_handoff_manifest.rows",
      import_rows,
      source_rows,
      [
        ["source_timeline_application"],
        ["source_review_row", "source_timeline_application"]
      ],
      "must match the corresponding eligible enclosing Repair summary review application"
    )
    |> validate_source_copies(
      "$.scheduler_handoff_manifest.rows",
      import_rows,
      summary_copies,
      [
        ["source_timeline_transition_application_summary"],
        ["source_review_row", "source_timeline_transition_application_summary"]
      ],
      "must match the complete enclosing Repair source timeline transition-application summary"
    )
  end

  defp validate_scheduler_handoff_fields(
         issues,
         _artifact,
         _source_rows,
         _summary_copies,
         _sources
       ),
       do: issues

  defp operator_application_row?(row) do
    Map.get(row, "review_type") == "timeline_diff_review" and
      repair_application_source?(row_source(row))
  end

  defp scheduler_handoff_application_row?(row) do
    (Map.get(row, "source_review_type") == "timeline_diff_review" or
       Map.get(row, "import_action") == "review_timeline_diff") and
      repair_application_source?(row_source(row))
  end

  defp repair_application_source?(source) when is_binary(source),
    do: String.starts_with?(source, @repair_source_prefix)

  defp repair_application_source?(_source), do: false

  defp review_required_applications(%{"review_applications" => applications})
       when is_list(applications),
       do:
         Enum.filter(
           applications,
           &(is_map(&1) and Map.get(&1, "requires_operator_review") == true)
         )

  defp review_required_applications(_summary), do: []
end
