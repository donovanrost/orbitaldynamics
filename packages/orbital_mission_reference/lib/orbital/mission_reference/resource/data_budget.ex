defmodule Orbital.MissionReference.Resource.DataBudget do
  @moduledoc "Build a recorder budget from the final spacecraft resource histories of an attitude study."
  alias Orbital.Artifact.Encoding
  alias Orbital.MissionReference.Design.AllocatedPasses

  def build(study, report, policy \\ %{}) do
    models =
      if partitions = report["verification_partitions"] do
        Stream.flat_map(partitions, fn
          %{"section" => "resource_feasibility", "asset_id" => id, "evidence" => evidence} ->
            [{id, evidence}]

          _ ->
            []
        end)
      else
        get_in(report, ["attitude_planning", "resource_feasibility", "assets"]) || %{}
      end

    assets =
      for {asset, evidence} <- models,
          model <- evidence["models"],
          model["assumptions"]["model"] == "fluid_recorder_v1" or
            model["reserve_certificate"]["model"] == "data_storage",
          reduce: %{} do
        assets ->
          if Map.has_key?(assets, asset),
            do: raise(ArgumentError, "expected one recorder per spacecraft")

          Map.put(assets, asset, ledger(study, report, asset, model))
      end

    assets =
      for {asset, models} <- get_in(study, ["resources", "assets"]) || %{},
          model <- models,
          model["model"] == "data_storage",
          not Map.has_key?(assets, asset),
          reduce: assets do
        acc ->
          Map.put(acc, asset, %{
            "coverage" => "indeterminate",
            "recorder_id" => model["id"],
            "study_id" => study["study_id"],
            "reasons" => ["missing_recorder_trace"]
          })
      end

    Orbital.DataStorage.budget(assets, policy)
  end

  defp ledger(study, report, asset, model) do
    cfg = model["assumptions"]

    operations =
      case get_in(study, ["operating_conditions", asset, "loads"]) do
        nil ->
          get_in(study, ["data_storage_operations", asset]) || %{}

        loads ->
          loads
          |> Map.take(~w(allocated_passes downlink_contacts))
          |> Map.new(fn {k, p} -> {k, p["value"]} end)
      end

    resolved = AllocatedPasses.expand!(operations, asset, report["time_system"]["scale"])

    if resolved["downlink_contacts"] && resolved["downlink_contacts"] != cfg["downlink_contacts"],
      do: raise(ArgumentError, "saved recorder contacts differ from study operations")

    wrapper = operations["allocated_passes"]

    base = %{
      "study_id" => study["study_id"],
      "recorder_id" => model["id"],
      "trace_digest" => Encoding.content_digest(model),
      "time_system" => report["time_system"]
    }

    base = if wrapper, do: Map.put(base, "allocated_passes", wrapper), else: base
    levels = model["levels"] || []

    if complete?(levels, study) do
      level = Enum.min_by(levels, & &1["sample_step_s"])
      samples = level["samples"]
      intervals = cfg["downlink_contacts"] || []

      contacts =
        if wrapper do
          Enum.map(wrapper["contacts"], fn c ->
            p = c["downlink_pass_capacity"]

            %{
              "contact_id" => p["contact_binding"]["contact_id"],
              "capacity_kind" => "pass_capacity",
              "capacity_id" => p["id"]
            }
          end)
        else
          intervals
          |> Enum.map(
            &%{
              "contact_id" => &1["contact_id"],
              "capacity_kind" => "declared_rate",
              "capacity_id" => :null,
              "source" => &1["source"]
            }
          )
          |> Enum.uniq_by(& &1["contact_id"])
        end

      activities =
        report["activities"]
        |> Enum.filter(&(&1["asset_id"] == asset))
        |> Enum.group_by(&("activity:" <> &1["request_id"]))

      {rows, deliveries} =
        samples
        |> Enum.with_index()
        |> Enum.flat_map_reduce(%{}, fn {s, index}, deliveries ->
          a = s["starts_at_s"]
          b = s["ends_at_s"]
          m = s["metrics"]

          common = %{
            "starts_at_s" => a,
            "ends_at_s" => b,
            "timing" => "interval",
            "evidence" => "samples/#{index}"
          }

          if b > a do
            gen =
              if m["generated_bit"] > 0,
                do: [
                  Map.merge(common, %{
                    "kind" => "generation",
                    "source_id" => source_id(activities, s),
                    "source_kind" =>
                      if(String.starts_with?(s["scope"], "activity:"),
                        do: "product",
                        else: "continuous"
                      ),
                    "amount" => m["generated_bit"] / (b - a)
                  })
                ],
                else: []

            # Only one playback stream consumes lots. A displaced offer
            # remains in resource evidence, outside the FIFO service curve.
            rate = get_in(s, ["mode", "parameters", "delivery_rate_bit_s"])

            cond do
              is_number(rate) and rate > 0 ->
                id = "delivery:" <> source_id(activities, s)

                contact = %{
                  "contact_id" => id,
                  "capacity_kind" => "declared_rate",
                  "capacity_id" => :null,
                  "source" => "Required payload playback"
                }

                {[offer(common, id, rate, rate) | gen], Map.put(deliveries, id, contact)}

              is_binary(m["contact_id"]) ->
                {[
                   offer(common, m["contact_id"], m["offered_rate_bit_s"], m["mode_tx_cap_bit_s"])
                   | gen
                 ], deliveries}

              true ->
                {gen, deliveries}
            end
          else
            {[], deliveries}
          end
        end)

      if Enum.any?(contacts, &Map.has_key?(deliveries, &1["contact_id"])),
        do: raise(ArgumentError, "allocated contact collides with required playback")

      contacts = contacts ++ Enum.sort_by(Map.values(deliveries), & &1["contact_id"])

      Map.merge(base, %{
        "coverage" => "supported",
        "capacity_bit" => cfg["capacity_bit"],
        "max_read_bit_s" => cfg["max_read_bit_s"],
        "max_write_bit_s" => cfg["max_write_bit_s"],
        "starts_at_s" => hd(samples)["starts_at_s"],
        "ends_at_s" => List.last(samples)["ends_at_s"],
        "sample_step_s" => level["sample_step_s"],
        "contacts" => contacts,
        "ledger" => rows,
        "initial_lots" => [
          %{"volume_bit" => level["initial_state"]["stored_bit"], "generated_at_s" => :null}
        ]
      })
    else
      Map.merge(base, %{
        "coverage" => "indeterminate",
        "reasons" => ["incomplete_or_inconsistent_recorder_levels"]
      })
    end
  end

  defp offer(interval, id, amount, cap),
    do:
      Map.merge(interval, %{
        "kind" => "offer",
        "contact_id" => id,
        "amount" => amount,
        "playback_cap" => cap
      })

  defp source_id(activities, %{"scope" => "activity:" <> _ = scope} = s) do
    [activity] =
      Enum.filter(
        Map.fetch!(activities, scope),
        &(&1["starts_at_s"] <= s["starts_at_s"] and &1["ends_at_s"] >= s["ends_at_s"])
      )

    activity["id"]
  end

  defp source_id(_, s), do: s["scope"]

  defp complete?([], _), do: false

  defp complete?(levels, study) do
    final = hd(levels)["final_state"]

    expected = study["resources"]["sample_steps_s"]

    Enum.sort(Enum.map(levels, & &1["sample_step_s"])) == Enum.sort(expected) and is_map(final) and
      Enum.all?(levels, fn l ->
        match?([_ | _], l["samples"]) and is_map(l["final_state"]) and
          length(l["samples"]) == l["requested_interval_count"] + 1 and
          hd(l["samples"])["starts_at_s"] == study["horizon"]["starts_at_s"] and
          List.last(l["samples"])["ends_at_s"] == study["horizon"]["ends_at_s"] and
          Enum.all?(Enum.chunk_every(l["samples"], 2, 1, :discard), fn [prev, next] ->
            prev["ends_at_s"] == next["starts_at_s"] and next["ends_at_s"] > next["starts_at_s"]
          end) and l["uncovered_intervals"] == [] and
          l["propagated_interval_count"] == l["requested_interval_count"] and
          Enum.all?(final, fn {k, v} ->
            is_number(l["final_state"][k]) and
              abs(v - l["final_state"][k]) <= 1.0e-9 * max(1, abs(v))
          end)
      end)
  end
end
