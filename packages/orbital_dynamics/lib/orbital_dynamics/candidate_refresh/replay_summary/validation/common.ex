defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.Validation.Common do
  @moduledoc false

  # The freshness, refresh-budget and schema-validation replays share one shape:
  # each summarizes the `<name>_report` source-report summary, read from the
  # candidate-source branch summary when present and from source-report
  # provenance otherwise, and re-exposes it as `source_report_<name>_` fields.

  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @identity_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"}
  ]

  def replay(refresh_or_artifact, name, summary_fun) do
    family = name <> "_report"
    branch_summary = branch_summary(refresh_or_artifact, family)

    report_summary =
      branch_summary ||
        refresh_or_artifact
        |> SourceReportSummary.build()
        |> get_in(["source_reports", family]) ||
        %{}

    {summary_source, replay_scope} = replay_context(name, branch_summary)
    summary_fun.(report_summary, summary_source, replay_scope)
  end

  @doc """
  The replay summary's `pressure_fields` and the source-report `specs` (see
  `SourceReportProjection`), plus the report identity fields, as
  `source_report_<name>_` fields.
  """
  def source_report_fields(
        refresh_or_artifact,
        source_reports,
        name,
        summary_fun,
        pressure_fields,
        specs
      ) do
    family = name <> "_report"
    prefix = "source_report_" <> name <> "_"
    branch_summary = branch_summary(refresh_or_artifact, family)
    {summary_source, replay_scope} = replay_context(name, branch_summary)

    summary =
      summary_fun.(
        branch_summary || Map.get(source_reports, family, %{}),
        summary_source,
        replay_scope
      )

    pressure_fields
    |> Map.new(&{prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, family, prefix, @identity_fields ++ specs)
    )
  end

  @doc "The replay summary envelope around a family's own `fields`, without nil values."
  def summary(name, report_summary, summary_source, replay_scope, fields) do
    %{
      "model" => "artifact_only_candidate_refresh_#{name}_replay_summary",
      "source" => summary_source,
      "contract" => contract(report_summary, "#{name}_report.v1"),
      "source_report_count" => summary_integer(report_summary, "count"),
      "source_report_row_count" => summary_integer(report_summary, "row_count"),
      "source_report_paths" => Map.get(report_summary, "paths", []),
      "trust_boundary_status" => Map.get(report_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(report_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_#{name}_replay_summary",
        "import_approval" => "not_granted_by_#{name}_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> ValueEncoding.compact_nil_values()
  end

  def summary_integer(%{} = summary, field) do
    case Map.get(summary, field) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {integer, ""} -> integer
          _parse -> 0
        end

      _value ->
        0
    end
  end

  def summary_integer(_summary, _field), do: 0

  defp contract(summary, default_contract) when map_size(summary) > 0 do
    case Map.get(summary, "contract", default_contract) do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  defp contract(_summary, _default_contract), do: nil

  defp replay_context(name, branch_summary) do
    if branch_summary do
      {
        "candidate_refresh.candidate_source.candidate_refresh_request_source_report_summary.#{name}_report",
        "#{name}_candidate_source_report_summary_only"
      }
    else
      {
        "candidate_refresh.source_report_provenance.#{name}_report",
        "#{name}_source_report_provenance_only"
      }
    end
  end

  defp branch_summary(refresh_or_artifact, family) do
    SourceReportSummary.branch_family(refresh_or_artifact, family, &InputProvenance.build/1)
  end
end
