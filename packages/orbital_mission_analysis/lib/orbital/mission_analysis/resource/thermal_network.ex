defmodule Orbital.MissionAnalysis.Resource.ThermalNetwork do
  @moduledoc """
  Coupled isothermal nodes with sampled thermostats and diffuse external radiation.
  Temperature extrema and crossings are numerical estimates, not certified bounds.
  """
  @behaviour Orbital.MissionAnalysis.Resource.Model
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Resource.{Thermal, Battery}
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray
  alias Orbital.MissionAnalysis.Path.{Result, CheckResult}
  alias Orbital.Foundation.Vector3, as: V
  alias __MODULE__.{Batch, Config, Limits, Solver}

  def screen_order(_session, _modes), do: :first_booking

  def id, do: "mission_analysis.resource.thermal_network"

  @doc "Catalog slots for the thermal properties of one installed component."
  def fidelity_declaration do
    params =
      for name <-
            ~w(heat_capacity_j_k survival_min_k survival_max_k operating_min_k operating_max_k),
          into: %{} do
        {name,
         %{
           "property" => name,
           "unit" => if(name == "heat_capacity_j_k", do: "J/K", else: "K"),
           "required" => true,
           "description" => String.replace(name, "_", " ") <> " per installed unit"
         }}
      end

    %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "thermal_network_v1"},
      "binding_parameters" => params,
      "component_kinds" => "any",
      "not_represented" => [],
      "out_of_scope" => [
        %{
          "id" => "other_properties",
          "description" =>
            "Only the declared capacity and temperature limits enter the node binding.",
          "properties" => [],
          "properties_except" => Enum.sort(Map.keys(params)),
          "conditions" => []
        }
      ]
    }
  end

  def prepare(asset, context, c) do
    s = Config.prepare(asset, context, c)

    {:ok, s,
     Map.merge(c, %{
       "model" => "thermal_network_v1",
       "integration" => "SDIRK2 step doubling or analytic linear singleton",
       "limits" => [
         "Left-edge sampled thermostat, held until the next grid boundary.",
         "Extrema use accepted endpoints unless a limit is reachable. Cubic Hermite extrema and crossings are not certified. Step doubling controls local endpoint error estimates, with no separate interpolation error control.",
         "Diffuse spherical Earth with uniform outgoing IR and sub-satellite cosine albedo."
       ]
     })}
  end

  defdelegate boundaries(s), to: Thermal
  defdelegate search_boundaries(s, source), to: Thermal

  def replay_deterministic?(s),
    do:
      Thermal.replay_deterministic?(s) and
        (is_nil(s[:battery]) or Battery.replay_deterministic?(s.battery.session))

  def initial(s) do
    state = %{
      "temperature_k" => Map.new(s.nodes, &{&1.id, &1.t}),
      "heaters" => Map.new(s.heaters, &{&1.id, &1.initial}),
      "thermal_history" => %{},
      "limiting_node" => :null,
      "heater_energy_j" => 0.0,
      "solver_retries" => 0
    }

    state =
      if s[:drives],
        do: Map.put(state, "linked_arrays", SolarArray.Drive.initial(s.drives)),
        else: state

    if s[:battery], do: Map.merge(state, s.battery.initial), else: state
  end

  @doc false
  def validate_pairs!(models) do
    ids = for %{module: __MODULE__, session: %{battery_id: id}} <- models, id != nil, do: id

    for %{module: Battery, id: id, session: %{generation_session: solar}} <- models do
      nodes =
        case solar do
          %{electrical: %{nodes: nodes}} -> nodes
          _ -> []
        end

      pair = Enum.find(models, &(&1.module == __MODULE__ and &1.session.battery_id == id))

      cond do
        nodes != [] and (is_nil(pair) or nodes -- pair.session.ids != []) ->
          raise ArgumentError, "string temperatures require matching paired thermal nodes"

        nodes == [] and not is_nil(pair) and pair.session.heaters == [] and
            is_nil(pair.session.battery_node) ->
          raise ArgumentError, "unused thermal battery link"

        true ->
          :ok
      end
    end

    for %{module: Battery, session: %{storage: :equivalent_circuit, circuit: c}, id: id} <- models do
      linked =
        Enum.any?(
          models,
          &(&1.module == __MODULE__ and &1.session.battery_id == id and
              is_integer(&1.session.battery_node))
        )

      if linked == is_number(c.temperature),
        do: raise(ArgumentError, "choose one battery temperature source")
    end

    for %{module: __MODULE__, session: %{battery_node: n, battery_id: id}} <- models,
        is_integer(n) do
      unless Enum.any?(
               models,
               &(&1.id == id and &1.module == Battery and
                   &1.session.storage == :equivalent_circuit)
             ),
             do: raise(ArgumentError, "battery heat requires a circuit")
    end

    unless Enum.uniq(ids) == ids and
             Enum.all?(ids, fn id ->
               Enum.any?(models, &(&1.id == id and &1.module == Battery))
             end),
           do: raise(ArgumentError, "heater requires one exclusively paired battery")
  end

  @doc false
  def initial_battery_temperature(models, id) do
    Enum.find_value(models, fn
      %{module: __MODULE__, session: %{battery_id: ^id, battery_node: n, nodes: nodes}}
      when is_integer(n) ->
        Enum.at(nodes, n).t

      _ ->
        nil
    end)
  end

  # Bind only after both contact searches. The pair then has one replay
  # cursor, model identity, checkpoint, status and evidence stream.
  @doc false
  def pair(models) do
    ids = for %{module: __MODULE__, session: %{battery_id: id}} <- models, id != nil, do: id

    if ids == [] do
      models
    else
      for m <- models, m.id not in ids do
        if m.module == __MODULE__ and m.session.battery_id != nil do
          Orbital.MissionAnalysis.Budget.count_stage("thermal_pair_trials")
          b = Enum.find(models, &(&1.id == m.session.battery_id))

          s =
            Map.merge(m.session, %{battery: b, shared_light: share_light?(m.session, b.session)})

          assumptions = Map.put(m.assumptions, "battery", b.assumptions)

          %{
            m
            | session: s,
              initial: initial(s),
              assumptions: assumptions,
              boundary_status:
                if(b.boundary_status == :complete, do: m.boundary_status, else: b.boundary_status)
          }
        else
          m
        end
      end
    end
  end

  # Cache a single set of brackets for identical deterministic searches.
  # The runtime sampler, asset and horizon are still checked by Runner.
  @doc false
  def contact_model(
        %{session: %{illumination: %{shadow_model: "finite_sun"} = light} = s} = model,
        models
      )
      when not is_nil(s.battery_id) do
    battery = Enum.find(models, &(&1.id == s.battery_id))

    if share_light?(s, battery.session) and
         light.search === battery.session.generation_session.search and
         replay_deterministic?(s) and Battery.replay_deterministic?(battery.session),
       do: battery,
       else: model
  end

  def contact_model(model, _), do: model

  defp share_light?(%{illumination: light}, %Battery.Session{
         generation_module: SolarArray,
         generation_session: generation
       }) do
    keys = [:scene, :shadow_model, :solar_distance, :solar_radius]

    Map.take(light, keys) === Map.take(generation, keys) and
      (light.shadow_model == "finite_sun" or is_nil(generation.reference_distance))
  end

  defp share_light?(_, _), do: false

  @doc "Sample a heat provider at a named node's interval-start temperature in K. Returns signed heat in W."
  def exchange(state, node, provider) when is_function(provider, 1) do
    temperature = Map.fetch!(state["temperature_k"], node)

    %{
      node =>
        Orbital.Foundation.Arguments.number!(
          provider.(temperature),
          "signed heat",
          -1.0e12,
          1.0e12
        )
    }
  end

  @doc false
  def precompute(s, state, segment, times, remaining) do
    {rows, bounds} = Batch.prepare(s, state, segment, times, remaining)

    for row <- rows do
      fn state, input, dt -> consume(s, state, input, dt, bounds, row) end
    end
  end

  defp consume(s, state, input, dt, bounds, {row, {_, g, l, p}, battery}) do
    Budget.count_stage("electrothermal_rows")
    session = s.battery.session

    session =
      if is_integer(s.battery_node) do
        id = Enum.at(s.ids, s.battery_node)
        put_in(session.circuit.temperature, state["temperature_k"][id])
      else
        session
      end

    load = elem(row, 2)
    electric = Battery.Batch.result({{dt, g, l + load, p}, battery}, state, session)
    complete(s, state, input, dt, bounds, row, electric)
  end

  defp consume(s, state, input, dt, bounds, row),
    do: complete(s, state, input, dt, bounds, row, nil)

  defp complete(
         s,
         state,
         input,
         dt,
         bounds,
         {next, flags, load, retries, accepted, {stored, heat, loss, residual}, evidence},
         electric
       ) do
    assessed = Batch.assess(evidence, bounds, state, input.interval_start_s)
    latches = Map.new(Enum.zip(Enum.map(s.heaters, & &1.id), flags))

    finish(
      s,
      state,
      input,
      dt,
      {next, latches, load, retries, assessed},
      {accepted, stored, heat, loss, residual},
      {%{}, nil, electric}
    )
  rescue
    ArithmeticError -> unknown(state)
  end

  def step(state, input, dt, s) do
    {_, result} =
      if dt == 0 do
        Budget.time_stage("thermal_initial_ms", fn -> advance(state, input, dt, s) end)
      else
        Budget.time_screen("thermal_endpoint_screen", fn -> advance(state, input, dt, s) end)
      end

    result
  end

  defp advance(state, input, dt, s) do
    input =
      if match?(%{battery: %{session: %{generation_session: %{electrical: _}}}}, s),
        do: Map.put(input, :solar_temperatures, state["temperature_k"]),
        else: input

    temps = Enum.map(s.ids, &Map.fetch!(state["temperature_k"], &1))

    with true <- is_nil(s.battery_id) or is_map(s[:battery]),
         {:ok, base, active} <- Config.inputs(s, input.mode, input.phase),
         {:ok, nodes, evidence, sample} <- environment(s, base, state, input, dt),
         {nodes, latches, load} <- thermostats(s, nodes, state, temps, input.mode["name"], dt),
         {:ok, nodes, electric} <- exchange_step(s, nodes, state, input, dt, load, sample),
         {:ok, next, loss, retries, steps} <-
           Solver.solve(nodes, s.edges, temps, dt, s.tolerance, s.budget) do
      {dense, {checks, history, limiting}} =
        Limits.assess(
          s,
          nodes,
          temps,
          steps,
          active,
          Map.get(input, :interval_start_s, 0.0),
          dt,
          state["thermal_history"]
        )

      stored =
        Enum.zip_with([nodes, next, temps], fn [{c, _, _, _, _}, y, x] -> c * (y - x) end)
        |> Enum.sum()

      heat = Enum.sum_by(nodes, &elem(&1, 1)) * dt

      {dense,
       finish(
         s,
         state,
         input,
         dt,
         {next, latches, load, retries, {checks, history, limiting}},
         {length(steps), stored, heat, loss, heat - loss - stored},
         {evidence, sample, electric}
       )}
    else
      _ -> {false, unknown(state)}
    end
  rescue
    ArithmeticError -> {false, unknown(state)}
  catch
    :invalid_thermal_geometry -> {false, unknown(state)}
  end

  defp finish(
         s,
         state,
         input,
         dt,
         {next, latches, load, retries, {checks, history, limiting}},
         {accepted, stored, heat, loss, residual},
         {evidence, sample, electric}
       ) do
    updated =
      %{
        state
        | "temperature_k" => Map.new(Enum.zip(s.ids, next)),
          "heaters" => latches,
          "thermal_history" => history,
          "heater_energy_j" => state["heater_energy_j"] + load * dt,
          "solver_retries" => state["solver_retries"] + retries
      }
      |> Map.put("limiting_node", limiting)

    updated =
      if evidence["arrays"],
        do: Map.put(updated, "linked_arrays", evidence["arrays"]),
        else: updated

    metrics =
      Map.merge(Map.delete(evidence, "arrays"), %{
        "heater_load_w" => load,
        "stored_heat_change_j" => stored,
        "integrated_heat_input_j" => heat,
        "integrated_rejected_heat_j" => loss,
        "energy_residual_j" => residual,
        "solver_retries" => retries,
        "accepted_steps" => accepted
      })

    if load > 0 and evidence["visible_fraction"] == 0,
      do: Budget.count_stage("thermal_eclipse_heating")

    case electric do
      nil ->
        electrical(s, updated, input, dt, load, checks, metrics, sample)

      {battery, result} ->
        {:ok, Map.merge(updated, battery),
         Result.build(checks ++ result.checks, Map.put(metrics, "battery", result.metrics))}
    end
  end

  defp unknown(state),
    do:
      {:ok, state,
       Result.build(
         [%CheckResult{id: "thermal_network_inputs_or_integration", status: :unknown}],
         %{}
       )}

  defp electric(b, s, state, input, dt, load, sample) do
    input =
      input
      |> Map.put(:base_load_w, get_in(input, [:mode, "parameters", "power_load_w"]))
      |> update_in([:mode, "parameters", "power_load_w"], fn x ->
        if is_number(x), do: x + load, else: x
      end)

    Battery.step(
      Map.take(state, Map.keys(b.initial)),
      input,
      dt,
      b.session,
      if(s[:shared_light], do: sample)
    )
  end

  defp exchange_step(%{battery_node: n, battery: b} = s, nodes, state, input, dt, load, sample)
       when is_integer(n) do
    id = Enum.at(s.ids, n)
    input = Map.put(input, :battery_temperature_k, state["temperature_k"][id])

    with {:ok, next, result} <-
           electric(b, s, state, input, dt, load, sample),
         false <- Result.outcome(result) == :unknown do
      heat =
        exchange(state, id, fn _ -> if dt > 0, do: result.metrics["heat_j"] / dt, else: 0.0 end)

      {:ok, List.update_at(nodes, n, &put_elem(&1, 1, elem(&1, 1) + heat[id])), {next, result}}
    end
  end

  defp exchange_step(_, nodes, _, _, _, _, _), do: {:ok, nodes, nil}

  defp electrical(%{battery: b} = s, state, input, dt, load, checks, metrics, sample) do
    with {:ok, battery, result} <- electric(b, s, state, input, dt, load, sample) do
      {:ok, Map.merge(state, battery),
       Result.build(checks ++ result.checks, Map.put(metrics, "battery", result.metrics))}
    end
  end

  defp electrical(_, state, _, _, _, checks, metrics, _),
    do: {:ok, state, Result.build(checks, metrics)}

  defp thermostats(s, nodes, state, temps, mode, dt) do
    Enum.reduce(s.heaters, {nodes, state["heaters"], 0.0}, fn h, {nodes, latches, load} ->
      t = Enum.at(temps, h.index)
      enabled = dt > 0 and (is_nil(h.modes) or mode in h.modes)

      on =
        cond do
          not enabled -> latches[h.id]
          t <= h.on -> true
          t >= h.off -> false
          true -> latches[h.id]
        end

      watts = if enabled and on, do: h.power, else: 0.0
      {add(nodes, h.index, watts, 0.0), Map.put(latches, h.id, on), load + watts}
    end)
  end

  defp add(nodes, i, w, r),
    do: List.update_at(nodes, i, fn {c, q, k, t, a} -> {c, q + w, k, t, a + r} end)

  defp environment(s, nodes, _, _, dt) when dt == 0 or not is_map_key(s, :surfaces),
    do: {:ok, nodes, %{}, nil}

  defp environment(s, base, state, input, dt) do
    nodes = base

    with {:ok, values, e, sample} <-
           Thermal.incident(s, Map.put(input, :arrays, state["linked_arrays"]), dt) do
      r = List.to_tuple(e["position_km"])
      d = V.norm(r)
      if d <= e["radius_km"], do: throw(:invalid_thermal_geometry)
      nadir = V.scale(r, -1 / d)
      sun = List.to_tuple(e["sun_inertial"])
      zenith = max(0.0, -V.dot(nadir, sun))
      rotation = SolarArray.body_rotation(input.pointing.quaternion)

      {loads, nodes} =
        Enum.zip([s.surfaces, s.props, values])
        |> Enum.map_reduce(nodes, fn {{axis, gain}, {i, albedo, ir, emission, space}, w}, nodes ->
          normal =
            case axis do
              {:array, id, side} ->
                V.scale(List.to_tuple(e["array_samples"][id]["normal_inertial"]), side)

              n ->
                Orbital.Astro.EarthOrientation.Matrix.rotate(rotation, n)
            end

          f = view_factor(e["radius_km"] / d, V.dot(nadir, normal))

          w =
            if not s.analytic and not match?({:array, _, _}, axis),
              do: gain * max(0.0, V.dot(normal, sun)),
              else: w

          direct = w * e["visible_fraction"]
          reflected = albedo * f * zenith
          terrestrial = ir * f
          background = space * (1 - f)

          {%{
             "earth_view" => f,
             "solar_w" => direct,
             "albedo_w" => reflected,
             "earth_ir_w" => terrestrial,
             "background_w" => background
           }, add(nodes, i, direct + reflected + terrestrial + background, emission)}
        end)

      # For a linear singleton, sum projections before applying the shadow
      # fraction, exactly as in Thermal. All IR terms vanish in this case.
      nodes =
        if s.analytic do
          reflected = Enum.sum_by(loads, & &1["albedo_w"])
          add(base, 0, Enum.sum(values) * e["visible_fraction"] + reflected, 0.0)
        else
          nodes
        end

      {:ok, nodes, Map.put(e, "surface_loads", loads), sample}
    end
  end

  @doc "Projected solid angle of a spherical Earth divided by pi, given radius/range and cosine to nadir."
  def view_factor(k, u) when k > 0 and k < 1 do
    cond do
      u >= k ->
        k * k * min(1.0, u)

      u <= -k ->
        0.0

      true ->
        c = :math.sqrt(1 - k * k)
        v = :math.sqrt(1 - u * u)
        x = max(-1.0, min(1.0, -c * u / (k * v)))

        max(
          0.0,
          (:math.acos(min(1.0, c / v)) - c * :math.sqrt(k * k - u * u) + k * k * u * :math.acos(x)) /
            :math.pi()
        )
    end
  end
end
