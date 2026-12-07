defmodule Orbital.ReplanningEvidence.RefreshFreshnessPressureEvents do
  @moduledoc false

  import Orbital.ReplanningEvidence.PressureSupport,
    only: [
      operator_review_trust_boundary: 1,
      put_if_present: 3,
      put_operator_review_row_fallback: 4
    ]

  alias Orbital.ReplanningEvidence.PressureSupport

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias Orbital.ReplanningEvidence.RefreshSourceReports

  def source(%{"source_freshness_report" => %{} = source} = row)
      when map_size(source) > 0 do
    {pressure_row(source, row), "source_freshness_report"}
  end

  def source(row), do: {pressure_row(row, row), "freshness_review"}

  def pressure_row(source, row) do
    source
    |> Encoding.stringify_keys()
    |> put_operator_review_row_fallback(row, "id", nil)
    |> put_operator_review_row_fallback(row, "freshness_status", nil)
    |> put_operator_review_row_fallback(row, "status", "freshness_status")
    |> put_operator_review_row_fallback(row, "state_quality_status", nil)
    |> put_operator_review_row_fallback(row, "accepted_snapshot_age_s", nil)
    |> put_operator_review_row_fallback(row, "horizon_start_offset_s", nil)
    |> put_operator_review_row_fallback(row, "max_snapshot_age_s", nil)
    |> put_operator_review_row_fallback(row, "max_horizon_start_offset_s", nil)
    |> put_operator_review_row_fallback(row, "stale_reasons", nil)
    |> put_operator_review_row_fallback(row, "unknown_reasons", nil)
    |> put_operator_review_row_fallback(row, "required_operator_action", nil)
    |> put_if_present("source_freshness_report", row["source_freshness_report"])
  end

  def review_row?(row) do
    (row["source_review_type"] == "freshness_review" or
       row["review_type"] == "freshness_review" or
       row["import_action"] == "review_refresh_freshness") and
      status(row) in ["stale", "unknown"]
  end

  def pressure_branch(row, source_path, index) do
    row
    |> pressure_event(source_path)
    |> PressureSupport.event_branch(
      {"derived_refresh_freshness_pressure_", "Derived refresh-freshness pressure "},
      source_path,
      fn -> pressure_identity(row, index) end
    )
  end

  def pressure_event(row, source_path) do
    case status(row) do
      status when status in ["stale", "unknown"] ->
        %{
          "type" => "refresh_freshness_pressure",
          "freshness_status" => status,
          "state_quality_status" => row["state_quality_status"],
          "accepted_snapshot_age_s" => row["accepted_snapshot_age_s"],
          "horizon_start_offset_s" => row["horizon_start_offset_s"],
          "max_snapshot_age_s" => row["max_snapshot_age_s"],
          "max_horizon_start_offset_s" => row["max_horizon_start_offset_s"],
          "stale_reasons" => row["stale_reasons"],
          "unknown_reasons" => row["unknown_reasons"],
          "required_operator_action" => row["required_operator_action"],
          "derivation_reasons" => ["refresh_freshness_pressure"],
          "feedback_source" => source_path,
          "feedback_scope" => "refresh_freshness",
          "feedback_key" => row["id"] || row["subject_id"] || status,
          "trust_boundary" => operator_review_trust_boundary(row),
          "source_freshness_report" => Map.get(row, "source_freshness_report", row)
        }
        |> Encoding.compact_map()

      _status ->
        nil
    end
  end

  def status(row) do
    row["freshness_status"] ||
      row["status"] ||
      get_in(row, ["source_freshness_report", "freshness_status"]) ||
      get_in(row, ["source_freshness_report", "status"])
  end

  def pressure_branches_from_sources(sources) do
    PressureSupport.branches_from_sources(
      sources,
      &RefreshSourceReports.pressure_rows/1,
      &pressure_branch/3
    )
  end

  defp pressure_identity(row, index) do
    [
      row["id"],
      row["subject_id"],
      status(row),
      index
    ]
    |> Enum.find(&(&1 not in [nil, ""]))
    |> Branch.fragment()
  end
end
