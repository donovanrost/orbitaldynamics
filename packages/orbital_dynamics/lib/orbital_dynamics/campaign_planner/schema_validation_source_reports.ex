defmodule OrbitalDynamics.CampaignPlanner.SchemaValidationSourceReports do
  @moduledoc false

  # Schema validation reports and batch reports.

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @keys ["source_schema_validation_report", "schema_validation_report"]
  @input_keys @keys ++
                ["source_schema_validation_batch_report", "schema_validation_batch_report"]

  def schema_validation_reports(mission_state) do
    mission_state = Collection.stringified(mission_state)

    Collection.direct(mission_state, "mission_state", @keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", @keys)
  end

  def schema_validation_reports(mission_state, key) when key in @input_keys,
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @input_keys, do: {key, &schema_validation_reports(&1, key)})
    )
  end

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)
end
