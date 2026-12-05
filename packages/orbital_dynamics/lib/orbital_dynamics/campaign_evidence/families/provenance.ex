defmodule OrbitalDynamics.CampaignEvidence.Families.Provenance do
  @moduledoc """
  The provenance stage's registry: for each family, the replay summary of its source report
  summary and the prefixed fields it contributes to the source report summary. The declarations
  live in `Families.<Family>.Provenance.declaration/0`; the engine is `Orbital.Lineage.Provenance`.
  """

  alias Orbital.Lineage.Provenance
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance

  @families %{
    contact_allocation: OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Provenance,
    link_capacity: OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Provenance
  }

  @doc "The replay summary of `family` for a candidate refresh or a refresh artifact."
  def replay(family, refresh_or_artifact) do
    declaration = declaration(family)
    key = declaration.key

    branch_summary =
      SourceReportSummary.branch_family(refresh_or_artifact, key, &InputProvenance.build/1)

    summary =
      branch_summary ||
        refresh_or_artifact
        |> SourceReportSummary.build()
        |> get_in(["source_reports", key]) ||
        %{}

    {source, scope} =
      if branch_summary do
        {"candidate_refresh.candidate_source.candidate_refresh_request_source_report_summary." <>
           key, "#{declaration.name}_candidate_source_report_summary_only"}
      else
        {"candidate_refresh.source_report_provenance." <> key,
         "#{declaration.name}_source_report_provenance_only"}
      end

    summary(family, summary, source, scope)
  end

  @doc "The replay summary of a family source report summary read from `source` in `scope`."
  def summary(family, family_summary, source, scope) do
    declaration = declaration(family)

    Provenance.summary(
      Map.put(declaration.replay, :assumptions, assumptions(declaration.name)),
      family_summary,
      source,
      scope
    )
  end

  @doc "The prefixed fields every declared family contributes to the source report summary."
  def source_report_fields(source_reports) do
    Enum.reduce(Map.keys(@families), %{}, fn family, fields ->
      Map.merge(fields, source_report_fields(family, source_reports))
    end)
  end

  @doc "The prefixed fields `family` contributes to the source report summary."
  def source_report_fields(family, source_reports) do
    declaration = declaration(family)

    replay =
      summary(
        family,
        Map.get(source_reports, declaration.key, %{}),
        "candidate_refresh.source_report_provenance." <> declaration.key,
        "#{declaration.name}_source_report_provenance_only"
      )

    Provenance.projection(declaration.projection, source_reports, declaration.key, replay)
  end

  # What a replay summary does not do, the same for every family.
  defp assumptions(name) do
    %{
      "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
      "operator_authority" => "not_granted_by_#{name}_replay_summary",
      "contact_allocation" => "not_performed_by_summary",
      "candidate_selection" => "not_performed_by_summary",
      "import_approval" => "not_granted_by_#{name}_replay_summary",
      "cadence_write" => "not_performed_by_summary",
      "candidate_generation" => "not_performed_by_summary"
    }
  end

  defp declaration(family), do: @families |> Map.fetch!(family) |> then(& &1.declaration())
end
