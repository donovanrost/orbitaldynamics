defmodule OrbitalDynamics.RealizedActivityFieldsTest do
  use ExUnit.Case, async: true
  alias Orbital.Activity.RealizedActivitySpec
  alias Orbital.Timeline.Feedback

  @base %{"id" => "run", "schema_contract" => "realized_activity.v2", "status" => "completed"}
  # The contract discriminator and three binding keys are consumed before normalization.
  @ingress ~w(schema_contract manifest_id handoff_row_id plan_revision)
  # Producer-specific deviations are raw review evidence with no numerical interpretation.
  @evidence ~w(deviations)

  test "each execution field contributes a normalized fact" do
    properties =
      JSON.decode!(File.read!("schemas/realized_activity.v2.schema.json"))["properties"]

    for field <- RealizedActivitySpec.field_names() -- (@ingress ++ @evidence) do
      base =
        case field do
          "actual_duration_s" ->
            Map.put(@base, "actual_data_rate_mbps", 8)

          "external_id" ->
            Map.put(@base, "trust_boundary", "declared")

          key when key in ~w(provider adapter adapter_version) ->
            Map.merge(@base, %{"external_id" => "source", "trust_boundary" => "declared"})

          _ ->
            @base
        end

      row = Map.put(base, field, sample(field, properties[field]["type"]))
      assert [] == RealizedActivitySpec.issues(base)
      assert [] == RealizedActivitySpec.issues(row), "invalid sample for #{field}"
      refute normalized(row) == normalized(base), "unused realized field #{field}"
    end
  end

  defp normalized(row),
    do: row |> Feedback.normalize_realized_activity() |> Map.delete("source_activity")

  defp sample("status", _), do: "failed"
  defp sample("direction", _), do: "downlink"
  defp sample("type", _), do: "observe"
  defp sample("execution_uncertainty", _), do: %{"timing_3sigma_s" => 0.1}
  defp sample("source_station_calendar_overlaps", _), do: [%{"id" => "abc"}]
  defp sample("station_calendar_reservation_expires_at_s", _), do: [1.0]
  defp sample("delta_v_km_s", _), do: [1.0, 2.0, 3.0]
  defp sample(_, "integer"), do: 1
  defp sample(_, "number"), do: 0.4
  defp sample(_, "boolean"), do: true
  defp sample(_, "object"), do: %{"id" => "abc"}
  defp sample(_, "array"), do: ["abc"]
  defp sample(_, "string"), do: "abc"
end
