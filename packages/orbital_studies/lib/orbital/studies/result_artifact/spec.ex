defmodule Orbital.Studies.ResultArtifact.Spec do
  @moduledoc """
  Contract of `result_artifact.v2` (`Orbital.Studies.ResultArtifact`): the artifact of one
  study run.

  Shapes are derived; the nested execution report is validated through its own contract
  (`contract/1`, resolved from the registered catalogues). The semantic checks keep the
  payload metrics consistent with the artifact's own top-level keys and reject atom-key
  aliases of trajectory fields.
  """

  use Orbital.Artifact.Spec,
    contract: "result_artifact.v2",
    family: "result_artifact",
    version: 2,
    nested_contracts: [
      "execution_report.v1",
      "maneuver_recommendation.v1",
      "maneuver_review_report.v2",
      "monte_carlo_reproducibility_report.v1",
      "constraint_report.v1"
    ]

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, expect_field_equals: 6]

  schema_version_field()
  field :generated_at, :string, required: true
  field :study_id, :stable_id, required: true
  @run_schema %{"properties" => %{"datasets" => Orbital.Studies.DatasetLock.schema(:recorded)}}
  field :run, :map, required: true, schema: @run_schema
  field :assumptions, :map, required: true
  field :metadata, :map, required: true

  field :trajectories, list_of(:object), required: true do
    field :scenario_id, :stable_id, required: true
    field :sample_count, :integer, required: true
    field :starts_at_s, :number, required: true
    field :ends_at_s, :number, required: true
    field :final_position_km, vector(3), required: true
    field :final_velocity_km_s, vector(3), required: true
    field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}
    field :eccentricity, :number
    field :final_radius_km, :number
    field :final_speed_km_s, :number
    field :node, :string
    field :semi_major_axis_km, :number
  end

  field :access_windows, list_of(:object), required: true do
    field :scenario_id, :stable_id, required: true
    field :ground_station_id, :stable_id, required: true
    field :starts_at_s, :number, required: true
    field :ends_at_s, :number, required: true
    field :assumptions, :map, schema: %{"additionalProperties" => true}
    field :duration_s, :number
    field :sample_count, :integer
    field :target_id, :stable_id
  end

  field :eclipse_intervals, list_of(:object), required: true do
    field :scenario_id, :stable_id, required: true
    field :starts_at_s, :number, required: true
    field :ends_at_s, :number, required: true
    field :assumptions, :map, schema: %{"additionalProperties" => true}
    field :duration_s, :number
    field :ground_station_id, :stable_id
    field :sample_count, :integer
    field :target_id, :stable_id
  end

  field :target_visibility_windows, list_of(:object), required: true do
    field :scenario_id, :stable_id, required: true
    field :target_id, :stable_id, required: true
    field :starts_at_s, :number, required: true
    field :ends_at_s, :number, required: true
    field :assumptions, :map, schema: %{"additionalProperties" => true}
    field :duration_s, :number
    field :ground_station_id, :stable_id
    field :sample_count, :integer
  end

  field :ground_track_crossings, list_of(:object), required: true do
    field :scenario_id, :stable_id, required: true
    field :event_type, enum(["latitude_crossing", "longitude_crossing"]), required: true
    field :crossing, enum(["latitude", "longitude"]), required: true
    field :target_deg, :number, required: true
    field :frame, enum(["inertial", "body_fixed"]), required: true
    field :starts_at_s, :number, required: true
    field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}
    field :crossing_direction, :string
    field :end_sample_index, :integer
    field :request_id, :stable_id
    field :sample_index, :integer
    field :start_sample_index, :integer
  end

  field :errors, :list, required: true
  field :execution_report, contract("execution_report.v1"), required: true

  field :payload_metrics, :object, required: true do
    field :schema_contract, :string, required: true, const: "result_payload_metrics.v1"
    field :encoding, :string, required: true
    field :artifact_body_bytes, :integer, required: true, min: 0
    field :top_level_key_count, :integer, required: true, min: 0

    field :sections, map_of(:object), required: true do
      field :bytes, :integer, required: true, min: 0
      field :row_count, :integer, min: 0, nullable: true
    end
  end

  field :maneuver_recommendations, :list
  field :campaign_plan, :map
  field :candidate_refresh, :map
  field :monte_carlo_reproducibility_report, :map
  field :constraint_report, :map
  field :maneuver_review_report, :map

  @atom_aliases [
    {"final_radius_km", :final_radius_km},
    {"final_speed_km_s", :final_speed_km_s},
    {"semi_major_axis_km", :semi_major_axis_km},
    {"eccentricity", :eccentricity},
    {"node", :node}
  ]

  def semantic_checks(artifact, path) do
    []
    |> dataset_checks(artifact, path)
    |> payload_metric_checks(path <> ".payload_metrics", artifact)
    |> trajectory_checks(path <> ".trajectories", artifact["trajectories"])
  end

  defp dataset_checks(issues, %{"run" => %{"datasets" => _}} = artifact, path) do
    case Orbital.Studies.DatasetLock.from_result(artifact) do
      {:ok, _} -> issues
      {:error, reason} -> [error(path <> ".run.datasets", inspect(reason)) | issues]
    end
  end

  defp dataset_checks(issues, _, _), do: issues

  defp payload_metric_checks(issues, path, artifact) do
    metrics = artifact["payload_metrics"]
    expected_keys = artifact |> Map.delete("payload_metrics") |> Map.keys() |> Enum.sort()

    issues =
      expect_field_equals(
        issues,
        path,
        metrics,
        "top_level_key_count",
        length(expected_keys),
        "must equal top-level artifact key count excluding payload_metrics"
      )

    if metrics["sections"] |> Map.keys() |> Enum.sort() == expected_keys,
      do: issues,
      else: [
        error(
          path <> ".sections",
          "must contain one section per top-level artifact key excluding payload_metrics"
        )
        | issues
      ]
  end

  # Optional trajectory fields are null-tolerant elsewhere, but a trajectory that carries one of
  # these keys must carry a real value: `nil` and `:null` are rejected, as before the spec.
  @present_numbers ["final_radius_km", "final_speed_km_s", "semi_major_axis_km", "eccentricity"]

  defp trajectory_checks(issues, path, rows) do
    rows
    |> Enum.with_index()
    |> Enum.reduce(issues, fn {row, index}, acc ->
      row_path = "#{path}[#{index}]"

      acc =
        Enum.reduce(@atom_aliases, acc, fn {field, atom_field}, inner ->
          if Map.has_key?(row, atom_field),
            do: [error("#{row_path}.#{field}", "atom-key alias is not allowed") | inner],
            else: inner
        end)

      acc =
        Enum.reduce(@present_numbers, acc, fn field, inner ->
          if Map.has_key?(row, field) and not is_number(row[field]),
            do: [error("#{row_path}.#{field}", "must be a number") | inner],
            else: inner
        end)

      if Map.has_key?(row, "node") and not is_binary(row["node"]),
        do: [error("#{row_path}.node", "must be a string") | acc],
        else: acc
    end)
  end
end
