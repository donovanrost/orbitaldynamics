defmodule Orbital.Campaign.FeedbackCorpus do
  @moduledoc false
  alias Orbital.Artifact.Encoding

  def plan(size, rich?) do
    for i <- 1..size do
      row = %{
        "id" => "a#{i}",
        "type" => "observe",
        "target_id" => "t#{rem(i, 100)}",
        "starts_at_s" => i * 10,
        "ends_at_s" => i * 10 + 5
      }

      if rich?, do: enrich(row, i), else: row
    end
  end

  defp enrich(row, i) do
    fields =
      case rem(i, 4) do
        0 ->
          %{
            "type" => "contact",
            "ground_station_id" => "s1",
            "direction" => "downlink",
            "estimated_throughput_mb" => "3.0"
          }

        1 ->
          %{"type" => "observe", "product_id" => "p#{i}", "data_volume_mb" => "4.0"}

        2 ->
          %{"type" => "command", "ground_station_id" => "s2", "direction" => "uplink"}

        3 ->
          %{"type" => "impulsive_burn", "delta_v_km_s" => [0.1, 0.0, 0.0]}
      end

    row =
      row
      |> Map.merge(fields)
      |> Map.put("metadata", %{"target_priority" => "2", "power_margin" => 0.5})

    case rem(i, 16) do
      k when k in [2, 3] -> Map.put(row, "timeline_id", "shared#{div(i, 16)}")
      4 -> Map.put(row, "dependency_activity_ids", ["a#{i - 1}"])
      5 -> Map.put(row, "exclusive_with_activity_ids", ["a#{i - 1}"])
      6 -> row |> Map.delete("starts_at_s") |> Map.put("start_s", "#{i * 10}")
      _ -> row
    end
  end

  # Exercise less frequent evidence in the golden corpus without changing
  # the workload used for before/after scaling measurements.
  def evidence_plan do
    plan(256, true)
    |> Enum.with_index(1)
    |> Enum.map(fn {row, i} ->
      extra =
        case rem(i, 64) do
          8 ->
            %{
              "station_calendar_entry_id" => "calendar",
              "station_reservation_id" => "reservation",
              "capacity_fraction" => 0.75,
              "link_margin_db" => 4.5,
              "carrier_lock" => true,
              "throughput_model" => %{"estimated_throughput_mb" => 2.5, "data_rate_mbps" => 4.0}
            }

          9 ->
            %{
              "locked" => true,
              "approval_status" => "approved",
              "source_window" => %{"id" => "window", "type" => "observe"},
              "temperature_c" => 24.0,
              "max_operating_temperature_c" => 35.0
            }

          10 ->
            %{
              "scheduler_handoff" => %{
                "activity_type" => "command",
                "external_id" => "external",
                "schema_contract" => "proposed_command.v2",
                "provider" => "scheduler"
              }
            }

          11 ->
            %{
              "execution_uncertainty" => %{
                "timing_3sigma_s" => 2.0,
                "delta_v_3sigma_km_s" => [0.01, 0.0, 0.0]
              }
            }

          _ ->
            %{}
        end

      Map.merge(row, extra)
    end)
  end

  def evidence_delivery(revision) do
    delivery(256, revision, "bulk", true)
    |> Enum.with_index(1)
    |> Enum.map(fn {row, i} ->
      case rem(i, 64) do
        8 ->
          Map.merge(row, %{
            "station_reservation_id" => "reservation",
            "capacity_fraction" => 0.5,
            "link_margin_db" => 3.0,
            "carrier_lock" => false,
            "link_quality_status" => "degraded"
          })

        9 ->
          Map.put(row, "actual_temperature_c", 27.0)

        11 ->
          Map.put(row, "execution_uncertainty", %{
            "timing_3sigma_s" => 1.5,
            "source" => "navigation"
          })

        _ ->
          row
      end
    end)
  end

  def review_inputs(plan, rows) do
    typed =
      Orbital.Activity.from_map!(%{
        "id" => "typed",
        "type" => "observe",
        "target_id" => "object",
        "starts_at_s" => 1,
        "ends_at_s" => 4
      })

    command = %{
      id: "atom",
      type: "command",
      starts_at_s: 6,
      ends_at_s: 9,
      metadata: %{locked: false}
    }

    observed = %{
      id: "typed-run",
      planned_activity_id: "typed",
      status: "completed",
      observation_result: %{outcome: "success"}
    }

    sent = %{
      id: "command-run",
      planned_activity_id: "atom",
      status: "failed",
      command_result: %{result: %{status: "failed"}}
    }

    {[typed, command | plan], [observed, sent | rows]}
  end

  def manifest(plan, revision) do
    template =
      Orbital.Review.HandoffManifest.from_planned_activity(
        Map.put(hd(plan), "schema_contract", "planned_activity.v2")
      )

    rows =
      for {activity, i} <- Enum.with_index(plan, 1) do
        %{
          "id" => activity["id"],
          "activity_id" => activity["id"],
          "rank" => i,
          "import_action" => "review_operational_timeline",
          "import_status" => "not_applicable"
        }
      end

    template
    |> Map.reject(fn {k, _} -> String.ends_with?(k, "_counts") end)
    |> Map.merge(%{
      "manifest_id" => "example",
      "row_count" => length(rows),
      "rows" => rows,
      "plan_revision" => revision
    })
  end

  def delivery(count, revision, mode, rich?) do
    Stream.map(1..count, fn i ->
      key =
        cond do
          mode == "duplicates" -> rem(i - 1, div(count, 2)) + 1
          rich? and rem(i, 16) == 15 -> i - 14
          true -> i
        end

      row = %{
        "schema_contract" => "realized_activity.v2",
        "manifest_id" => "example",
        "handoff_row_id" => "a#{key}",
        "plan_revision" => revision,
        "id" => "r#{i}",
        "planned_activity_id" => "a#{key}",
        "status" => "completed",
        "actual_starts_at_s" => i * 10 + 1,
        "actual_ends_at_s" => i * 10 + 6,
        "actual_data_volume_mb" => 1.0
      }

      if rich?, do: outcome(row, i), else: row
    end)
  end

  defp outcome(row, i) do
    state = :rand.seed_s(:exsss, {17, 42, i})
    {quality, _} = :rand.uniform_s(state)

    row =
      case rem(i, 4) do
        0 -> Map.merge(row, %{"actual_throughput_mb" => 2.5, "contact_success" => true})
        1 -> Map.merge(row, %{"image_quality_score" => quality, "payload_available" => false})
        2 -> Map.merge(row, %{"command_success" => false, "status" => "failed"})
        3 -> Map.merge(row, %{"maneuver_success" => true, "delta_v_km_s" => [0.0, 0.0, 0.1]})
      end

    case rem(i, 16) do
      k when k in [2, 7] ->
        row
        |> Map.drop(~w(manifest_id handoff_row_id plan_revision planned_activity_id))
        |> Map.put("timeline_id", if(k == 2, do: "shared#{div(i, 16)}", else: "unknown#{i}"))

      15 ->
        Map.put(row, "id", "r#{i - 14}")

      _ ->
        row
    end
  end

  def malformed(rows),
    do: [
      nil,
      %{},
      %{"status" => "unknown", "id" => "bad"},
      %{id: "atom", status: "executed"} | rows
    ]

  def start, do: :crypto.hash_init(:sha256)

  def add(row, hash) do
    bytes = Encoding.canonical_json(row)
    :crypto.hash_update(hash, [<<IO.iodata_length(bytes)::64>>, bytes])
  end

  def finish(hash), do: hash |> :crypto.hash_final() |> Base.encode16(case: :lower)
  def digest(rows), do: rows |> Enum.reduce(start(), &add/2) |> finish()

  def report(%{"rows" => rows} = report),
    do: Map.delete(report, "rows") |> add(Enum.reduce(rows, start(), &add/2)) |> finish()
end
