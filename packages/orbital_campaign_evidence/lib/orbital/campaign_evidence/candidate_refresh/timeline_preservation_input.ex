defmodule Orbital.CampaignEvidence.CandidateRefresh.TimelinePreservationInput do
  @moduledoc """
  The timeline preservation provenance of a candidate refresh (or a preservation report or status
  artifact): the one place that turns such an artifact into its preservation review rows (no operator review code), which
  `Families.TimelinePreservation.Provenance` then reads as data.
  """

  alias Orbital.CampaignEvidence.Families.TimelinePreservation.Provenance
  alias Orbital.CampaignEvidence.Families.TimelinePreservation.Rows
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  @doc "The provenance projection of the timeline preservation rows of `refresh_or_artifact`."
  def replay(refresh_or_artifact), do: refresh_or_artifact |> packages() |> Provenance.replay()

  @doc "The pressure flags of the refresh's timeline preservation rows, all `false` without any."
  def source_report_fields(refresh_or_artifact) do
    if input?(refresh_or_artifact) do
      refresh_or_artifact |> packages() |> Provenance.source_report_fields()
    else
      Provenance.absent_fields()
    end
  end

  @doc "Whether `value` is, or carries, a timeline preservation report or status."
  def input?(value) when is_list(value), do: Enum.any?(value, &input?/1)

  def input?(%{} = value) do
    artifact = ValueEncoding.stringify_keys(value)

    Map.get(artifact, "schema_contract") in [
      "timeline_preservation_report.v1",
      "timeline_preservation_status.v1"
    ] or
      direct_input?(artifact) or
      input?(Map.get(artifact, "candidate_source")) or
      input?(Map.get(artifact, "source_result_artifact")) or
      input?(Map.get(artifact, "result_artifact"))
  end

  def input?(_value), do: false

  # The review packages of the artifact and of its candidate source, as the stage reads them.
  defp packages(refresh_or_artifact) do
    %{
      "package" => package(refresh_or_artifact),
      "branch_package" => refresh_or_artifact |> candidate_source() |> package()
    }
  end

  defp direct_input?(artifact) do
    Enum.any?(
      [
        "source_timeline_preservation_report",
        "timeline_preservation_report",
        "source_timeline_preservation_status",
        "timeline_preservation_status"
      ],
      fn key -> value?(Map.get(artifact, key)) end
    )
  end

  defp value?(value) when is_list(value), do: Enum.any?(value, &value?/1)
  defp value?(%{}), do: true
  defp value?(_value), do: false

  defp candidate_source(refresh_or_artifact) do
    artifact = ValueEncoding.stringify_keys(refresh_or_artifact)
    candidate_source = Map.get(artifact, "candidate_source")

    cond do
      is_map(candidate_source) and
          Map.has_key?(candidate_source, "candidate_refresh_request_source_report_summary") ->
        candidate_source

      Map.has_key?(artifact, "candidate_refresh_request_source_report_summary") ->
        artifact

      true ->
        nil
    end
  end

  defp package(nil), do: nil

  # The review rows of the artifact, as a package-shaped map the stage reads as data.
  defp package(refresh_or_artifact) do
    artifact = ValueEncoding.stringify_keys(refresh_or_artifact)

    rows =
      case Map.get(artifact, "schema_contract") do
        "timeline_preservation_report.v1" ->
          Rows.report_rows(artifact)

        "timeline_preservation_status.v1" ->
          Rows.status_rows(artifact, "timeline_preservation_status.status")

        _schema_contract ->
          Rows.candidate_refresh_rows(artifact)
      end

    %{"rows" => rows}
  end
end
