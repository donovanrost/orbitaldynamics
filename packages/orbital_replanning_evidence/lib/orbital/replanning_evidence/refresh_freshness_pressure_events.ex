defmodule Orbital.ReplanningEvidence.RefreshFreshnessPressureEvents do
  @moduledoc false

  import Orbital.ReplanningEvidence.PressureSupport, only: [put_if_present: 3]

  alias Orbital.Artifact.Encoding
  alias Orbital.ReplanningEvidence.PressureEvent
  alias Orbital.ReplanningEvidence.PressureSupport
  alias Orbital.ReplanningEvidence.RefreshSourceReports

  @event_fields ~w(state_quality_status accepted_snapshot_age_s horizon_start_offset_s
                   max_snapshot_age_s max_horizon_start_offset_s stale_reasons unknown_reasons
                   required_operator_action)

  def source(%{"source_freshness_report" => %{} = source} = row)
      when map_size(source) > 0 do
    {pressure_row(source, row), "source_freshness_report"}
  end

  def source(row), do: {pressure_row(row, row), "freshness_review"}

  def pressure_row(source, row) do
    source
    |> Encoding.stringify_keys()
    |> PressureSupport.put_row_fallbacks(
      row,
      ["id", "freshness_status", {"status", "freshness_status"}] ++ @event_fields
    )
    |> put_if_present("source_freshness_report", row["source_freshness_report"])
  end

  def review_row?(row) do
    (row["source_review_type"] == "freshness_review" or
       row["review_type"] == "freshness_review" or
       row["import_action"] == "review_refresh_freshness") and
      status(row) in ["stale", "unknown"]
  end

  def pressure_branch(row, source_path, index),
    do: PressureEvent.branch(spec(), row, source_path, index)

  def pressure_event(row, source_path), do: PressureEvent.event(spec(), row, source_path)

  def status(row) do
    row["freshness_status"] ||
      row["status"] ||
      get_in(row, ["source_freshness_report", "freshness_status"]) ||
      get_in(row, ["source_freshness_report", "status"])
  end

  def pressure_branches_from_sources(sources),
    do: PressureEvent.branches_from_sources(spec(), sources)

  defp spec do
    %{
      type: "refresh_freshness_pressure",
      scope: "refresh_freshness",
      reason: "refresh_freshness_pressure",
      reviewable: &(status(&1) in ["stale", "unknown"]),
      fields: @event_fields,
      extra: fn row ->
        %{
          "freshness_status" => status(row),
          "source_freshness_report" => Map.get(row, "source_freshness_report", row)
        }
      end,
      key: ["id", "subject_id", &status/1],
      identity: ["id", "subject_id", &status/1],
      prefixes: {"derived_refresh_freshness_pressure_", "Derived refresh-freshness pressure "},
      rows: &RefreshSourceReports.pressure_rows/1
    }
  end
end
