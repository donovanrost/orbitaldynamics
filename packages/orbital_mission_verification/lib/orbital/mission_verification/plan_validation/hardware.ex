defmodule Orbital.MissionVerification.PlanValidation.Hardware do
  @moduledoc "Independent reconstruction from revision-pinned JSON records and operating conditions."
  alias Orbital.MissionVerification.PlanValidation.Checker, as: C

  alias Orbital.MissionVerification.PlanValidation.Network
  @network "mission_analysis.resource.thermal_network"
  @battery "mission_analysis.resource.battery"
  @array "mission_analysis.resource_generation.solar_array"
  @wheels "mission_analysis.resource.reaction_wheels"
  @conditioner "mission_reference.power_conditioning"
  @thermal ~w(heat_capacity_j_k conductance_w_k minimum_temperature_k maximum_temperature_k)
  @payloads %{
    "illumination" => ~w(max_mirror_incidence_deg max_tracking_rate_deg_s),
    "imaging" => ~w(max_off_nadir_deg max_tracking_rate_deg_s compression_ratio),
    "transceiver" => ~w(maximum_residual_look_angle_deg)
  }
  @states %{
    "battery" => {"initial_wh", "battery_energy_wh"},
    "reaction_wheels" => {"initial_momentum_nms", "wheel_momentum_nms"},
    "thermal" => {"initial_temperature_k", "thermal_temperature_k"},
    "data_storage" => {"initial_bit", "data_storage_bit"}
  }

  def verify(inputs, report) do
    verify!(inputs, report)
    :ok
  rescue
    e in [
      MatchError,
      CaseClauseError,
      BadBooleanError,
      KeyError,
      BadMapError,
      FunctionClauseError,
      Protocol.UndefinedError,
      ArithmeticError,
      ArgumentError
    ] ->
      {:error, Exception.message(e)}
  end

  def verify!(inputs, report) do
    check(
      Map.take(inputs["study"], ~w(spacecraft_designs operating_conditions)) == %{},
      "unexpanded design"
    )

    case {Map.fetch(inputs, "hardware"), Map.fetch(report, "design_provenance")} do
      {:error, :error} ->
        :ok

      {{:ok, h}, {:ok, refs}} when is_map(h) and is_map(refs) ->
        verify_sources(inputs, report, h, refs)

      _ ->
        check(false, "orphan hardware or provenance")
    end
  end

  def same?(parent, child) do
    parent["payload"]["inputs"]["hardware"] === child["payload"]["inputs"]["hardware"] and
      parent["payload"]["report"]["design_provenance"] ===
        child["payload"]["report"]["design_provenance"]
  end

  defp verify_sources(i, r, h, refs) do
    check(
      keys(h) ==
        ~w(authored_payloads catalog operating_conditions provenance_sha256 spacecraft_designs static),
      "hardware fields"
    )

    check(keys(h["catalog"]) == ~w(bindings dataset records), "catalog fields")
    designs = h["spacecraft_designs"]
    check(C.digest(refs) == h["provenance_sha256"], "provenance digest")

    check(
      Enum.all?([refs, h["operating_conditions"], h["static"]], &(keys(&1) == keys(designs))),
      "design ownership"
    )

    catalog = h["catalog"]
    instances = Enum.flat_map(Map.values(designs), & &1["instances"])
    records = index(catalog["records"], Enum.map(instances, & &1["component"]), "record_revision")

    bindings =
      index(catalog["bindings"], Enum.flat_map(instances, & &1["bindings"]), "binding_revision")

    assets = Map.new(i["mission"]["assets"], &{&1["id"], &1})
    check(keys(assets) == keys(h["authored_payloads"]), "asset ownership")

    for {id, a} <- assets do
      authored = h["authored_payloads"][id]
      designed = if designs[id], do: keys(h["static"][id]["payloads"]), else: []
      check(Enum.sort(authored ++ designed) == keys(a["payloads"] || %{}), "payload ownership")
    end

    for {id, d} <- designs do
      ref = refs[id]
      c = ref["compilation"]
      binding = ref["study_binding"]
      conditions = h["operating_conditions"][id]
      static = h["static"][id]

      check(
        c["design"] === Map.put(Map.take(d, ~w(id design_revision)), "sha256", C.digest(d)) and
          c["catalog"] === catalog["dataset"],
        "design or catalog"
      )

      check(
        ref["sha256"] == C.digest(c) and ref["sha256"] == binding["compilation_sha256"] and
          ref["sha256"] == ref["fidelity"]["compilation_sha256"] and
          C.digest(ref["fidelity"]) == ref["fidelity_sha256"],
        "compilation or fidelity"
      )

      check(
        C.digest(conditions) == ref["conditions_sha256"] and
          binding["conditions"]["sha256"] == ref["conditions_sha256"],
        "conditions"
      )

      check(
        C.digest(static) == c["hardware_sha256"] and
          C.digest(ref["mass_budget"]) == c["mass_budget_sha256"],
        "hardware or mass budget"
      )

      asset = Map.fetch!(assets, id)

      check(
        asset["dry_mass_kg"] ===
          Map.fetch!(ref["mass_budget"]["totals"], binding["dry_mass_basis"]),
        "mass basis"
      )

      entries =
        for instance <- d["instances"],
            pin <- instance["bindings"],
            do: select(instance, pin, records, bindings)

      check(Enum.map(entries, & &1.selection) === c["selections"], "component selections")
      groups = Enum.group_by(entries, & &1.model)
      params = values(d["parameters"])

      op =
        conditions
        |> Map.take(~w(initial_state environment loads policy envelope))
        |> Map.values()
        |> Enum.reduce(%{}, fn block, acc -> Map.merge(acc, values(block)) end)

      check(
        binding["dry_mass_basis"] == Map.get(op, "dry_mass_basis", "with_system_margin"),
        "mass selection"
      )

      payloads = payloads(groups, params)
      check(payloads === static["payloads"], "static payloads")

      for {key, v} <- payloads do
        extra =
          if key == "illumination",
            do:
              Map.take(
                op,
                ~w(atmospheric_transmission solar_irradiance_w_m2 solar_angular_diameter_deg)
              ),
            else: %{}

        check(asset["payloads"][key] === Map.merge(v, extra), "effective payload")
      end

      rows = resources(groups, params)
      check(equal?(rows, static["resources"]), "static hardware reconstruction")

      if rows != [] do
        actual = i["study"]["resources"]["assets"][id]
        ledger = get_in(i, ["execution", "last_update", "assets", id])

        expected =
          Enum.map(rows, fn row ->
            config =
              operate(
                row["model"],
                row["configuration"],
                op,
                {id, i["study"]["horizon"]["time_scale"]}
              )

            config =
              if row["model"] == "thermal_network" do
                if i["execution"],
                  do: Network.reset(config, ledger["thermal_network_state"][row["id"]]),
                  else: config
              else
                {field, key} = @states[row["model"]]

                if i["execution"],
                  do: Map.put(config, field, Map.fetch!(ledger[key], row["id"])),
                  else: config
              end

            Map.put(row, "configuration", config)
          end)

        check(equal?(actual, expected), "effective resources")

        for {row, want} <- Enum.zip(actual, expected), row["model"] != "thermal_network" do
          {field, _} = @states[row["model"]]
          check(row["configuration"][field] === want["configuration"][field], "initial state")
        end
      end

      if groups[@array] do
        battery =
          Enum.find(
            r["attitude_planning"]["resource_feasibility"]["assets"][id]["models"],
            &(&1["id"] == "battery" or &1["assumptions"]["battery_resource_id"] == "battery")
          )

        generation =
          Enum.find(i["study"]["resources"]["assets"][id], &(&1["id"] == "battery"))[
            "configuration"
          ]["generation"]

        expected = Orbital.MissionVerification.PlanValidation.SolarRating.derive(generation)

        check(
          equal?(binding["panel_ratings"], expected) and
            (battery["assumptions"]["battery"] || battery["assumptions"])[
              "generation_assumptions"
            ]["panel_ratings"] ===
              binding["panel_ratings"],
          "solar ratings"
        )
      end

      loads(
        groups["components.electrical_load"] || [],
        op["mode_equipment_states"],
        i["study"]["path_constraints"]["assets"][id]["modes"],
        binding["mode_loads"]
      )
    end
  end

  defp index(rows, pins, rev) do
    key = fn v -> {v["id"], v[rev]} end

    check(
      Enum.map(rows, &key.(&1["value"])) == Enum.sort(Enum.uniq(Enum.map(pins, key))),
      "catalog extract"
    )

    Map.new(rows, fn row ->
      check(keys(row) == ~w(origin value), "catalog item")
      {key.(row["value"]), row}
    end)
  end

  defp select(instance, pin, records, bindings) do
    component = instance["component"]
    record = Map.fetch!(records, {component["id"], component["record_revision"]})
    binding = Map.fetch!(bindings, {pin["id"], pin["binding_revision"]})
    b = binding["value"]

    check(
      C.digest(b) == pin["sha256"] and
        b["component"] === Map.put(component, "sha256", C.digest(record["value"])),
      "catalog pin"
    )

    facts =
      Map.new(b["parameters"], fn {name, selection} ->
        fact = Map.fetch!(record["value"]["facts"], selection["fact"])
        check(fact["type"] == "quantity" and fact["unit"] == selection["unit"], "fact unit")
        {name, Map.fetch!(fact, selection["statistic"])}
      end)

    selection = %{
      "origin" => %{"component" => record["origin"], "binding" => binding["origin"]},
      "binding" => pin,
      "component" => b["component"],
      "model" => b["model"],
      "instance" => instance["id"],
      "quantity" => instance["quantity"]
    }

    %{
      selection: selection,
      model: b["model"]["id"],
      variant: b["model"]["variant"],
      facts: facts,
      instance: instance,
      n: instance["quantity"],
      rating:
        get_in(record, [
          "value",
          "facts",
          get_in(b, ["parameters", "efficiency", "fact"]),
          "conditions"
        ])
    }
  end

  defp payloads(groups, params) do
    for {"mission_analysis.model." <> name, entries} <- groups, into: %{} do
      [entry] = entries
      check(entry.n == 1, "payload quantity")
      {name, Map.merge(entry.facts, Map.take(params, Map.fetch!(@payloads, name)))}
    end
  end

  defp resources(g, p) do
    packs = g[@battery] || []
    wheels = g[@wheels] || []
    thermal = Map.take(p, @thermal)

    rows = [
      {"battery", "battery", if(packs != [], do: battery(g, p, packs))},
      {"wheels", "reaction_wheels", if(wheels != [], do: wheels(wheels, p))},
      {"node", "thermal", if(thermal != %{}, do: thermal)},
      {"network", "thermal_network", if(g[@network], do: network(g[@network], p))},
      {"recorder", "data_storage", if(g["data_storage"], do: recorder(g["data_storage"]))}
    ]

    for {id, model, config} <- rows,
        config != nil,
        do: %{"id" => id, "model" => model, "configuration" => config}
  end

  defp network(entries, p) do
    nodes =
      for e <- entries, i <- 1..e.n do
        id = e.instance["id"]

        %{
          "id" => if(e.n == 1, do: id, else: id <> "_" <> Integer.to_string(i)),
          "heat_capacity_j_k" => e.facts["heat_capacity_j_k"],
          "survival" => [e.facts["survival_min_k"], e.facts["survival_max_k"]],
          "operating" => [e.facts["operating_min_k"], e.facts["operating_max_k"]]
        }
      end

    for k <-
          ~w(couplings surfaces heaters absolute_tolerance_k max_substeps_per_interval battery_resource_id),
        Map.has_key?(p, "thermal_" <> k),
        into: %{"nodes" => nodes},
        do: {k, p["thermal_" <> k]}
  end

  defp recorder([e]) do
    {capacity, rest} = Map.pop!(e.facts, "usable_capacity_bit")
    Map.put(rest, "capacity_bit", capacity)
  end

  defp wheels(entries, p) do
    units =
      for e <- entries,
          axis <- e.instance["mounting"],
          do: Map.put(e.facts, "wheel_axes_body", axis["axis_body"])

    check(length(units) == Enum.sum_by(entries, & &1.n), "wheel unit count")

    for key <- ~w(wheel_axes_body momentum_capacity_nms max_motor_torque_nm),
        into: Map.take(p, ~w(inertia_tensor_kg_m2 max_unload_torque_body_nm)),
        do: {key, Enum.map(units, &Map.fetch!(&1, key))}
  end

  defp battery(g, p, packs) do
    pack = hd(packs)
    check(Enum.all?(packs, &(&1.facts === pack.facts)), "heterogeneous packs")
    n = Enum.sum_by(packs, & &1.n)

    conditioner =
      case g[@conditioner] do
        nil -> %{}
        [unit] -> unit.facts
      end

    v = p |> Map.merge(pack.facts) |> Map.merge(conditioner)
    base = %{"capacity_wh" => n * v["capacity_wh"]}

    storage =
      Enum.reduce(~w(charge discharge), base, fn dir, acc ->
        efficiency = dir <> "_efficiency"
        regulator = v[dir <> "_regulator_efficiency"]

        eta =
          if conditioner == %{} and pack.variant != "rate_limited_energy_balance_v2",
            do: v[efficiency],
            else: regulator * v["cell_" <> efficiency]

        acc = Map.put(acc, efficiency, eta)

        if watts = pack.facts["max_" <> dir <> "_terminal_w"] do
          limit = if dir == "charge", do: n * watts / regulator, else: n * watts * regulator
          Map.put(acc, "max_" <> dir <> "_bus_w", limit)
        else
          acc
        end
      end)

    if panels = g[@array] do
      list =
        for e <- panels, {mount, index} <- Enum.with_index(e.instance["mounting"], 1) do
          base =
            Map.take(e.facts, ~w(area_m2 efficiency))
            |> Map.merge(%{
              "id" => e.instance["id"] <> "-" <> Integer.to_string(index),
              "normal_body" => mount["normal_body"]
            })

          base =
            if id = mount["drive"] do
              [drive] =
                Enum.filter(g["mission_analysis.solar_array_drive"], &(&1.instance["id"] == id))

              [%{"joints" => geometry}] = drive.instance["mounting"]

              check(
                drive.n == 1 and length(geometry) == drive.facts["joint_count"],
                "drive mounting"
              )

              joints =
                for {j, i} <- Enum.with_index(geometry, 1) do
                  for key <- ~w(min_deg max_deg max_rate_deg_s max_accel_deg_s2),
                      into: j,
                      do: {key, Map.fetch!(drive.facts, "j#{i}_#{key}")}
                end

              Map.put(base, "drive", %{"joints" => joints})
            else
              base
            end

          if e.variant == "body_fixed_solar_array_v1",
            do: base,
            else: Map.put(base, "rating", rating(e, p))
        end

      gen =
        Map.merge(Map.take(conditioner, ["max_array_input_w"]), %{
          "kind" => "solar_array",
          "panels" => list,
          "bus_efficiency" => conditioner["array_conversion_efficiency"] || p["bus_efficiency"]
        })

      Map.put(storage, "generation", gen)
    else
      storage
    end
  end

  defp rating(e, p) do
    c = e.rating
    temp = c["temperature"]

    included =
      case c["included"]["text"] do
        "none" ->
          []

        text ->
          text |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.uniq() |> Enum.sort()
      end

    base = %{
      "basis" => c["basis"]["text"],
      "included" => included,
      "spectrum" => "AM0",
      "reference_temperature_k" => temp["value"] + if(temp["unit"] == "Cel", do: 273.15, else: 0),
      "reference_irradiance_w_m2" => c["irradiance"]["value"]
    }

    for k <- ~w(wiring mismatch),
        Map.has_key?(p, "array_" <> k),
        into: Map.merge(base, Map.drop(e.facts, ~w(area_m2 efficiency))),
        do: {k, p["array_" <> k]}
  end

  defp operate("battery", c, o, _) do
    reserve =
      if depth = o["max_depth_of_discharge"],
        do: c["capacity_wh"] * (1 - depth),
        else: o["reserve_wh"]

    gen =
      if c["generation"] do
        env =
          Map.take(
            o,
            ~w(array_commands shadow_model irradiance solar_irradiance_w_m2 solar_array_temperature_k life_losses array_age_years solar_distance_km solar_radius_km event_search)
          )

        Map.merge(
          c["generation"],
          if(o["irradiance"], do: Map.delete(env, "solar_irradiance_w_m2"), else: env)
        )
      else
        o["generation"]
      end

    Map.merge(c, %{
      "initial_wh" => o["initial_wh"],
      "phase_load_w" => o["phase_load_w"],
      "reserve_wh" => reserve,
      "generation" => gen
    })
  end

  defp operate("thermal_network", c, o, _) do
    c = Network.reset(c, o["network_state"]) |> Map.put("phase_heat_w", o["network_phase_heat_w"])
    if o["network_environment"], do: Map.put(c, "environment", o["network_environment"]), else: c
  end

  defp operate("thermal", c, o, _),
    do: Map.merge(c, Map.take(o, ~w(initial_temperature_k sink_temperature_k phase_heat_w)))

  defp operate("reaction_wheels", c, o, _),
    do:
      Map.merge(
        c,
        Map.take(
          o,
          ~w(initial_momentum_nms disturbance_torque_body_nm unload_modes allocation momentum_headroom_fraction torque_headroom_fraction)
        )
      )

  defp operate("data_storage", c, o, {id, scale}) do
    o
    |> Map.take(
      ~w(initial_bit phase_data_rate_bit_s reserve_bit downlink_contacts allocated_passes)
    )
    |> Orbital.MissionVerification.PlanValidation.DataStorage.expand_passes(id, scale)
    |> then(&Map.merge(c, &1))
  end

  defp loads([], nil, _, nil), do: :ok

  defp loads(entries, activities, modes, report) do
    devices = Map.new(entries, &{&1.instance["id"], &1})

    check(
      keys(activities) == keys(modes) and keys(report["modes"]) == keys(modes),
      "mode coverage"
    )

    for {mode, items} <- activities do
      check(keys(items) == keys(devices), "equipment coverage")

      total =
        Enum.sum_by(items, fn {id, terms} ->
          e = devices[id]

          {units, watts} =
            Enum.reduce(terms, {0, 0}, fn term, {u, w} ->
              n = term["units"]
              f = term["fraction"]

              check(
                is_integer(n) and n in 1..e.n and is_number(f) and f >= 0 and f <= 1,
                "equipment duty"
              )

              {u + n * f, w + n * f * Map.fetch!(e.facts, term["state"])}
            end)

          check(abs(units - e.n) <= 1.0e-9 * e.n, "equipment conservation")
          watts
        end)

      check(
        C.near?(modes[mode]["power_load_w"], total) and
          C.near?(report["modes"][mode]["power_load_w"], total),
        "mode power"
      )
    end
  end

  defp values(m), do: Map.new(m, fn {k, v} -> {k, Map.fetch!(v, "value")} end)
  defp keys(m), do: Enum.sort(Map.keys(m))

  def equal?(a, b) when is_map(a) and is_map(b),
    do: keys(a) == keys(b) and Enum.all?(a, fn {k, v} -> equal?(v, b[k]) end)

  def equal?(a, b) when is_list(a) and is_list(b),
    do: length(a) == length(b) and Enum.zip(a, b) |> Enum.all?(fn {x, y} -> equal?(x, y) end)

  def equal?(a, b) when is_number(a) and is_number(b), do: C.near?(a, b)
  def equal?(a, b), do: a === b
  defp check(true, _), do: :ok
  defp check(false, what), do: raise(ArgumentError, "hardware mismatch: " <> what)
end
