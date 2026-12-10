defmodule Orbital.Resources.ResourceProjection.DataBudget do
  @moduledoc "Translate a selected campaign's resource evidence to a bounded recorder ledger."
  alias Orbital.Artifact.Encoding
  alias Orbital.DataStorage.Recorder
  alias Orbital.Link.ContactCapacity

  def build(plan, policy \\ %{}) do
    projection = Map.fetch!(plan, "resource_projection_report")
    stop = plan["planning_horizon"]["duration_s"]
    activities = Map.new(plan["activities"], &{&1["id"], &1})

    if map_size(activities) != length(plan["activities"]),
      do: raise(ArgumentError, "duplicate campaign activity")

    summaries = Map.new(projection["projected_resources"], &{&1["spacecraft_id"], &1})

    ids =
      (Map.keys(summaries) ++
         Enum.map(plan["activities"], &(&1["spacecraft_id"] || &1["scenario_id"])))
      |> Enum.uniq()

    base = %{
      "plan_id" => plan["plan_id"],
      "projection_digest" => Encoding.content_digest(projection),
      "timing_model" => "uniform_volume_over_declared_duration_or_atomic_at_epoch"
    }

    assets =
      Map.new(ids, fn id ->
        s = summaries[id]

        rows =
          if is_map(s),
            do:
              Enum.filter(
                s["activity_resource_flow"],
                &(&1["resource_effect_status"] == "projected")
              ),
            else: []

        valid =
          is_binary(id) and is_map(s) and is_number(stop) and stop >= 0 and
            is_number(s["storage_capacity_mb"]) and is_number(s["starting_storage_used_mb"]) and
            s["starting_storage_used_mb"] >= 0 and
            s["starting_storage_used_mb"] <= s["storage_capacity_mb"] and
            Enum.all?(rows, fn r ->
              is_number(r["starts_at_s"]) and is_number(r["ends_at_s"] || r["starts_at_s"])
            end) and
            projection["invalid_activity_input_count"] == 0 and
            projection["invalid_resource_summary_input_count"] == 0

        data =
          if valid do
            flows = Enum.map(rows, &flow(&1, Map.fetch!(activities, &1["activity_id"])))

            Map.merge(base, %{
              "coverage" => "supported",
              "starts_at_s" => 0,
              "ends_at_s" => stop,
              "capacity_bit" => Recorder.bits(s["storage_capacity_mb"]),
              "ratings_source" => s["resource_provenance"] || %{},
              "initial_lots" => [
                %{
                  "volume_bit" => Recorder.bits(s["starting_storage_used_mb"]),
                  "generated_at_s" => :null
                }
              ],
              "ledger" => Enum.flat_map(flows, &elem(&1, 0)),
              "contacts" => Enum.flat_map(flows, &elem(&1, 1))
            })
          else
            Map.merge(base, %{
              "coverage" => "indeterminate",
              "reasons" => ["missing_or_invalid_projection_inputs"]
            })
          end

        {id, data}
      end)

    Orbital.DataStorage.budget(assets, policy)
  end

  defp flow(row, activity) do
    id = row["activity_id"]
    a = row["starts_at_s"]
    b = row["ends_at_s"] || a

    common = %{
      "starts_at_s" => a,
      "ends_at_s" => b,
      "timing" => if(b == a, do: "instant", else: "interval"),
      "evidence" => id
    }

    gen =
      if row["storage_produced_mb"] > 0 do
        [
          Map.merge(common, %{
            "kind" => "generation",
            "source_id" => id,
            "amount" => rate(row["storage_produced_mb"], a, b)
          })
        ]
      else
        []
      end

    if is_number(row["planned_downlink_mb"]) do
      capacity = ContactCapacity.evidence(activity)

      kind =
        case capacity do
          %{"schema_contract" => "downlink_pass_capacity.v1"} -> "pass_capacity"
          nil -> "declared_rate"
          _ -> "point_budget"
        end

      contact = %{
        "contact_id" => id,
        "capacity_id" => if(capacity, do: capacity["id"], else: :null),
        "capacity_kind" => kind
      }

      fraction = row["capacity_fraction"] || 1

      volume =
        row["actual_data_volume_mb"] || row["planned_data_volume_mb"] ||
          row["planned_downlink_mb"]

      offers =
        if kind == "pass_capacity" do
          usable = Enum.sum(for s <- capacity["segments"], do: s["ends_at_s"] - s["starts_at_s"])

          for s <- capacity["segments"] do
            unless a <= s["starts_at_s"] and s["ends_at_s"] <= b,
              do: raise(ArgumentError, "pass segment outside projected activity")

            Map.merge(common, %{
              "kind" => "offer",
              "contact_id" => id,
              "timing" => "interval",
              "starts_at_s" => s["starts_at_s"],
              "ends_at_s" => s["ends_at_s"],
              "amount" => s["information_rate_bps"] * fraction,
              "playback_cap" => Recorder.bits(volume) / usable
            })
          end
        else
          offered =
            if capacity,
              do: ContactCapacity.volume_mb(capacity) * fraction,
              else: row["planned_downlink_mb"]

          [
            Map.merge(common, %{
              "kind" => "offer",
              "contact_id" => id,
              "amount" => rate(offered, a, b),
              "playback_cap" => rate(volume, a, b)
            })
          ]
        end

      {gen ++ offers, [contact]}
    else
      {gen, []}
    end
  end

  defp rate(volume, a, a), do: Recorder.bits(volume)
  defp rate(volume, a, b), do: Recorder.bits(volume) / (b - a)
end
