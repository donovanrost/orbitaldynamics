defmodule Orbital.Replanning.Contracts.CampaignRepairStationReservationHoldImportReadinessSummaryHandoffContracts do
  @moduledoc false

  alias Orbital.Review.OperatorReview.StationReservation

  import Orbital.Replanning.Contracts.CampaignRepairHandoffValidation,
    only: [
      indexed_rows: 2,
      row_source: 1,
      validate_equal: 5,
      validate_source_copies: 6,
      validate_source_identities: 6
    ]

  @source "campaign_repair.source_station_reservation_hold_import_readiness_summary"

  def validate(issues, artifact) when is_map(artifact) do
    expected_rows = source_rows(artifact)
    expected_sources = Enum.map(expected_rows, &Map.get(&1, "source"))
    source_reservations = Enum.map(expected_rows, &Map.get(&1, "source_station_reservation"))

    issues
    |> validate_operator_handoff(artifact, expected_sources, source_reservations)
    |> validate_scheduler_handoff_fields(artifact, expected_sources, source_reservations)
  end

  def validate(issues, _artifact), do: issues

  defp validate_operator_handoff(
         issues,
         %{"operator_review_package" => %{} = package},
         expected_sources,
         source_reservations
       ) do
    review_rows = indexed_rows(Map.get(package, "rows"), &operator_summary_row?/1)

    issues
    |> validate_equal(
      "$.operator_review_package.rows",
      length(review_rows),
      length(expected_sources),
      "must contain the exact source station-reservation hold import-readiness rows"
    )
    |> validate_source_identities(
      "$.operator_review_package.rows",
      review_rows,
      expected_sources,
      [["source"]],
      "must match the enclosing source station-reservation hold import-readiness identity"
    )
    |> validate_source_copies(
      "$.operator_review_package.rows",
      review_rows,
      source_reservations,
      [["source_station_reservation"]],
      "must match the corresponding enclosing source station-reservation hold import-readiness row"
    )
  end

  defp validate_operator_handoff(
         issues,
         _artifact,
         _expected_sources,
         _source_reservations
       ),
       do: issues

  defp validate_scheduler_handoff_fields(
         issues,
         %{"scheduler_handoff_manifest" => %{} = manifest},
         expected_sources,
         source_reservations
       ) do
    import_rows = indexed_rows(Map.get(manifest, "rows"), &scheduler_handoff_summary_row?/1)

    issues
    |> validate_equal(
      "$.scheduler_handoff_manifest.rows",
      length(import_rows),
      length(expected_sources),
      "must contain the exact source station-reservation hold import-readiness import rows"
    )
    |> validate_source_identities(
      "$.scheduler_handoff_manifest.rows",
      import_rows,
      expected_sources,
      [["source"], ["source_review_row", "source"]],
      "must match the enclosing source station-reservation hold import-readiness identity"
    )
    |> validate_source_copies(
      "$.scheduler_handoff_manifest.rows",
      import_rows,
      source_reservations,
      [["source_station_reservation"], ["source_review_row", "source_station_reservation"]],
      "must match the corresponding enclosing source station-reservation hold import-readiness row"
    )
  end

  defp validate_scheduler_handoff_fields(
         issues,
         _artifact,
         _expected_sources,
         _source_reservations
       ),
       do: issues

  defp source_rows(%{
         "source_station_reservation_hold_import_readiness_summary" =>
           %{
             "schema_contract" => "station_reservation_hold_import_readiness_summary.v2"
           } = summary
       }) do
    StationReservation.source_report_rows(summary, @source)
  end

  defp source_rows(_artifact), do: []

  defp operator_summary_row?(row) do
    Map.get(row, "review_type") == "station_reservation_review" and
      hold_import_readiness_source?(row_source(row))
  end

  defp scheduler_handoff_summary_row?(row) do
    (Map.get(row, "source_review_type") == "station_reservation_review" or
       Map.get(row, "import_action") == "review_station_reservation") and
      hold_import_readiness_source?(row_source(row))
  end

  defp hold_import_readiness_source?(source) when is_binary(source),
    do: String.starts_with?(source, @source)

  defp hold_import_readiness_source?(_source), do: false
end
