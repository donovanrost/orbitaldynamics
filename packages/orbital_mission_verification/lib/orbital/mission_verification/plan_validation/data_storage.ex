defmodule Orbital.MissionVerification.PlanValidation.DataStorage do
  @moduledoc "Independent recorder accounting from allocated contacts, modes and saved motion phases."
  alias Orbital.MissionVerification.PlanValidation.{Checker, ResourceTimeline}

  def with_operations!(%{"data_storage_operations" => operations} = study)
      when is_map(operations) do
    Enum.reduce(operations, Map.delete(study, "data_storage_operations"), fn {asset, values},
                                                                             acc ->
      values = expand_passes(values, asset, study["horizon"]["time_scale"])
      rows = get_in(acc, ["resources", "assets", asset]) || []

      require!(
        Enum.count(rows, &(&1["model"] == "data_storage")) == 1 and is_map(values) and
          Map.keys(values) -- ~w(initial_bit downlink_contacts) == [],
        "invalid recorder operating inputs"
      )

      updated =
        Enum.map(rows, fn row ->
          if row["model"] == "data_storage" do
            update_in(row["configuration"], fn config ->
              require!(
                Enum.all?(Map.keys(values), &(not Map.has_key?(config, &1))),
                "duplicate recorder operating input"
              )

              Map.merge(config, values)
            end)
          else
            row
          end
        end)

      put_in(acc, ["resources", "assets", asset], updated)
    end)
  end

  def with_operations!(%{"data_storage_operations" => _}),
    do: raise(ArgumentError, "invalid recorder operating inputs")

  def with_operations!(study), do: study

  def expand_passes(%{"allocated_passes" => wrapper} = values, asset, scale) do
    require!(
      not Map.has_key?(values, "downlink_contacts") and wrapper["epoch_origin"] == "J2000" and
        wrapper["time_scale"] == scale and is_binary(wrapper["source"]) and
        String.trim(wrapper["source"]) != "",
      "invalid pass time declaration"
    )

    rows =
      Enum.flat_map(wrapper["contacts"], fn c ->
        p = c["downlink_pass_capacity"]
        b = p["contact_binding"]

        require!(
          p["id"] ==
            "downlink_pass_capacity:" <>
              Orbital.Artifact.Encoding.content_digest(Map.delete(p, "id")) and
            c["effective_allocation_status"] == "allocated" and b["spacecraft_id"] == asset and
            b["contact_id"] == (c["contact_id"] || c["id"]) and
            Enum.all?(
              ~w(spacecraft_id ground_station_id starts_at_s ends_at_s),
              &(b[&1] == c[&1])
            ),
          "pass capacity binding mismatch"
        )

        for s <- p["segments"] do
          %{
            "starts_at_s" => s["starts_at_s"],
            "ends_at_s" => s["ends_at_s"],
            "rate_bit_s" => s["information_rate_bps"],
            "contact_id" => b["contact_id"],
            "efficiency" => 1.0,
            "source" => p["id"]
          }
        end
      end)

    values
    |> Map.delete("allocated_passes")
    |> Map.put("downlink_contacts", Enum.sort_by(rows, & &1["starts_at_s"]))
  end

  def expand_passes(values, _, _), do: values

  def check(inputs, report, label) do
    study = with_operations!(inputs["study"])

    for {asset, models} <- get_in(study, ["resources", "assets"]) || %{},
        m <- models,
        m["model"] == "data_storage",
        reduce: {[], %{}} do
      {issues, expected} ->
        path = label <> "/" <> asset <> "/" <> m["id"]

        try do
          stored = replay!(study, inputs, report, asset, m)

          {issues,
           Map.update(expected, asset, %{m["id"] => stored}, &Map.put(&1, m["id"], stored))}
        rescue
          e in [ArgumentError, KeyError, BadMapError, MatchError, ArithmeticError] ->
            {[Checker.issue("storage_timeline", path, Exception.message(e)) | issues], expected}
        catch
          :storage_bound_only ->
            {[
               Checker.issue(
                 "storage_certificate_unsupported",
                 path,
                 "idle storage certificate has no exact volume history for independent replay",
                 "unsupported"
               )
               | issues
             ], expected}
        end
    end
  end

  defp replay!(study, inputs, report, asset, model) do
    c = model["configuration"]
    initial = Map.get(c, "initial_bit", 0)
    reserve = Map.get(c, "reserve_bit", 0)
    capacity = c["capacity_bit"]

    require!(
      is_number(capacity) and capacity > 0 and bounded?(initial, capacity) and
        bounded?(reserve, capacity) and
        nonnegative?(c["max_write_bit_s"]) and nonnegative?(c["max_read_bit_s"]),
      "invalid recorder ratings or initial fill"
    )

    contacts = Map.get(c, "downlink_contacts", []) |> Enum.sort_by(& &1["starts_at_s"])

    Enum.reduce(contacts, nil, fn row, last ->
      require!(
        is_number(row["starts_at_s"]) and is_number(row["ends_at_s"]) and
          row["ends_at_s"] > row["starts_at_s"] and
          (is_nil(last) or row["starts_at_s"] >= last) and is_binary(row["contact_id"]) and
          is_binary(row["source"]) and
          nonnegative?(row["rate_bit_s"]) and bounded?(row["efficiency"], 1) and
          row["efficiency"] > 0,
        "invalid allocated contact"
      )

      row["ends_at_s"]
    end)

    modes = study["path_constraints"]["assets"][asset]["modes"]

    [saved] =
      Enum.filter(
        get_in(report, ["attitude_planning", "resource_feasibility", "assets", asset, "models"]) ||
          [],
        &(&1["id"] == model["id"])
      )

    if saved["levels"] == [] and saved["resolution_status"] == "certified_by_storage_bound" and
         saved["reserve_certificate"]["method"] == "zero_downlink_idle_storage_bound",
       do: throw(:storage_bound_only)

    phases = ResourceTimeline.segments(inputs, report, asset)

    require!(
      saved["status"] == "supported" and
        Enum.map(saved["levels"], & &1["sample_step_s"]) ==
          Enum.sort(study["resources"]["sample_steps_s"], :desc),
      "recorder status or cadence mismatch"
    )

    state = %{
      "stored_bit" => initial,
      "written_bit" => 0,
      "generated_bit" => 0,
      "downlinked_bit" => 0,
      "lost_bit" => 0,
      "unused_downlink_bit" => 0
    }

    edges = Enum.flat_map(contacts, &[&1["starts_at_s"], &1["ends_at_s"]])

    for level <- saved["levels"] do
      first = hd(phases).a
      last = List.last(phases).b
      samples = level["samples"]

      require!(
        same?(level["initial_state"], state) and hd(samples)["ends_at_s"] == first,
        "initial recorder state mismatch"
      )

      {final, stop} =
        Enum.reduce(Enum.with_index(samples), {state, first}, fn {sample, index},
                                                                 {before, previous} ->
          a = sample["starts_at_s"]
          b = sample["ends_at_s"]
          t = a + (b - a) / 2

          require!(
            a == previous and (b > a or (index == 0 and b == first)) and
              b - a <= level["sample_step_s"] + 1.0e-6 and
              sample["epoch_s"] == b and sample["evaluated_at_s"] == t and
              not Enum.any?(edges, &(&1 > a and &1 < b)),
            "recorder sample coverage mismatch"
          )

          phase = Enum.find(phases, &(&1.a <= t and t < &1.b))

          require!(
            phase && phase.a <= a && phase.b >= b && sample["phase"] == phase.phase &&
              sample["scope"] == phase.scope &&
              sample["mode"] == %{"name" => phase.mode, "parameters" => modes[phase.mode]},
            "recorder sample phase mismatch"
          )

          contact = Enum.find(contacts, &(&1["starts_at_s"] <= t and t < &1["ends_at_s"]))

          after_state =
            interval!(before, sample, modes[phase.mode], phase.phase, contact, c, b - a)

          {after_state, b}
        end)

      require!(
        level["status"] == "supported" and stop == last and level["evaluated_through_s"] == last and
          same?(level["final_state"], final),
        "final recorder state or coverage mismatch"
      )

      final["stored_bit"]
    end
    |> List.last()
  end

  defp interval!(before, sample, mode, phase, contact, c, dt) do
    phase_rate = Map.get(Map.get(c, "phase_data_rate_bit_s", %{}), phase, 0)
    required = Map.get(mode, "delivery_rate_bit_s", 0)
    tx = Map.get(mode, "downlink_rate_cap_bit_s", 0)

    require!(
      nonnegative?(mode["data_rate_bit_s"]) and nonnegative?(tx) and nonnegative?(required) and
        nonnegative?(phase_rate),
      "missing or invalid mode/phase data rate"
    )

    generation = mode["data_rate_bit_s"] + phase_rate
    offered = if contact, do: contact["rate_bit_s"] * contact["efficiency"], else: 0
    service = if required > 0, do: required, else: Enum.min([offered, tx, c["max_read_bit_s"]])
    input = min(generation, c["max_write_bit_s"]) * dt
    stored = before["stored_bit"]
    down = min(service * dt, stored + input)
    written = min(input, c["capacity_bit"] - stored + down)

    next =
      if down < service * dt,
        do: 0,
        else: min(c["capacity_bit"], max(0, stored + (written - down)))

    overflow = input - written
    excess = max(0, generation - c["max_write_bit_s"]) * dt
    unused = max(0, service * dt - down)

    increments = %{
      "written_bit" => written,
      "generated_bit" => generation * dt,
      "downlinked_bit" => if(required > 0, do: 0, else: down),
      "unused_downlink_bit" => if(required > 0, do: offered * dt, else: unused)
    }

    increments =
      if required > 0 do
        Map.merge(increments, %{"delivered_bit" => down, "preempted_downlink_bit" => offered * dt})
      else
        increments
      end

    metrics =
      increments
      |> Map.merge(%{
        "contact_id" => if(contact, do: contact["contact_id"], else: :null),
        "offered_rate_bit_s" => offered,
        "downlink_rate_bit_s" => if(required > 0, do: 0, else: service),
        "read_limit_bit_s" => c["max_read_bit_s"],
        "mode_tx_cap_bit_s" => tx,
        "overflow_bit" => overflow,
        "write_rate_excess_bit" => excess
      })

    state =
      before
      |> Map.merge(Map.put(increments, "lost_bit", overflow + excess), fn _, old, inc ->
        old + inc
      end)
      |> Map.put("stored_bit", next)

    require!(
      same?(metrics, sample["metrics"]) and same?(state, sample["state"]),
      "recorder volumes, contact or rates disagree with replay"
    )

    margins = %{
      "data_storage_capacity" => {c["capacity_bit"] - max(stored, next) - overflow, "bit"},
      "data_storage_write_rate" => {c["max_write_bit_s"] - generation, "bit/s"}
    }

    margins =
      if required > 0 do
        Map.merge(margins, %{
          "data_storage_read_rate" => {c["max_read_bit_s"] - required, "bit/s"},
          "data_storage_delivery" =>
            {stored + (min(generation, c["max_write_bit_s"]) - required) * dt, "bit"}
        })
      else
        margins
      end

    margins =
      if Map.get(c, "reserve_bit", 0) > 0,
        do:
          Map.put(
            margins,
            "data_storage_reserve",
            {c["capacity_bit"] - c["reserve_bit"] - max(stored, next), "bit"}
          ),
        else: margins

    require!(
      Enum.sort(Enum.map(sample["checks"], & &1["id"])) == Enum.sort(Map.keys(margins)) and
        Enum.all?(sample["checks"], fn check ->
          {margin, unit} = margins[check["id"]]

          margin >= 0 and check["status"] == "supported" and check["margin_unit"] == unit and
            same?(check["margin"], margin)
        end),
      "recorder constraint violated or saved margin differs"
    )

    state
  end

  defp bounded?(x, cap), do: nonnegative?(x) and x <= cap
  defp nonnegative?(x), do: is_number(x) and x >= 0

  defp same?(a, b) when is_number(a) and is_number(b),
    do: abs(a - b) <= 1.0e-8 + 1.0e-12 * max(abs(a), abs(b))

  defp same?(a, b) when is_map(a) and is_map(b),
    do: map_size(a) == map_size(b) and Enum.all?(a, fn {k, v} -> same?(v, b[k]) end)

  defp same?(a, b), do: a == b
  defp require!(true, _), do: :ok
  defp require!(_, msg), do: raise(ArgumentError, msg)
end
