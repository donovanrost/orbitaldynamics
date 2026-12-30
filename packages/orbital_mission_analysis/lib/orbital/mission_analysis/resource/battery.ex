defmodule Orbital.MissionAnalysis.Resource.Battery do
  @moduledoc """
  Battery storage with explicit mode/phase loads and a replaceable generation provider.
  Power is watts, stored energy watt-hours, time seconds. Surplus is charged with
  declared efficiency; deficits are supplied with declared discharge efficiency.
  Capacity clips excess generation; unmet demand and curtailed surplus are bus-side watt-hours. Stored energy is battery-side, never negative
  storage. Source geometry is owned by the configured generation provider;
  choose equivalent_circuit storage for voltage, heat and study-level ageing.
  """
  @behaviour Orbital.MissionAnalysis.Resource.Model
  alias Orbital.MissionAnalysis.Path.CheckResult
  alias __MODULE__.{Circuit, Bus}
  alias Orbital.MissionAnalysis.Support
  alias Orbital.Foundation.Arguments
  alias Orbital.MissionAnalysis.Path.Result

  def id, do: "mission_analysis.resource.battery"

  @doc "Binding inputs and limits of this model for component fidelity reports."
  def fidelity_declaration,
    do: %{
      "schema_contract" => "model_fidelity_declaration.v1",
      "model" => %{"id" => id(), "variant" => "ideal_energy_balance_v1"},
      "validation_record" => id() <> ".ideal_energy_balance_v1",
      "component_kinds" => ["battery"],
      "binding_parameters" => %{
        "capacity_wh" => %{
          "unit" => "Wh",
          "required" => true,
          "property" => "energy",
          "description" => "Energy stored at full charge."
        },
        "charge_efficiency" => %{
          "unit" => "1",
          "required" => false,
          "property" => "charge_efficiency",
          "description" => "Fraction of surplus bus energy stored."
        },
        "discharge_efficiency" => %{
          "unit" => "1",
          "required" => false,
          "property" => "discharge_efficiency",
          "description" => "Fraction of discharged energy delivered to the bus."
        }
      },
      "not_represented" => [
        %{
          "id" => "thermal",
          "description" =>
            "Heat storage and temperature limits belong to a separate thermal resource.",
          "properties" =>
            ~w(heat_capacity_j_k operating_min_k operating_max_k survival_min_k survival_max_k),
          "conditions" => []
        },
        %{
          "id" => "temperature",
          "description" => "Capacity and efficiencies are constant with temperature.",
          "properties" => ["temperature_coefficient"],
          "conditions" => ["temperature"]
        },
        %{
          "id" => "ageing",
          "description" => "Capacity does not fade with age or cycles.",
          "properties" => ["cycle_life", "capacity_fade"],
          "conditions" => []
        },
        %{
          "id" => "voltage",
          "description" => "The energy balance has no terminal voltage state.",
          "properties" => ["internal_resistance", "discharge_curve"],
          "conditions" => []
        },
        %{
          "id" => "rate",
          "description" => "Capacity does not vary with discharge rate.",
          "properties" => ["rate_capacity"],
          "conditions" => ["discharge_rate"]
        },
        %{
          "id" => "self_discharge",
          "description" => "Stored energy has no passive self-discharge term.",
          "properties" => ["self_discharge_rate"],
          "conditions" => []
        }
      ],
      "out_of_scope" => [
        %{
          "id" => "mass",
          "description" => "Part mass does not enter this model.",
          "properties" => ["mass"],
          "conditions" => []
        }
      ]
    }

  @rate_keys ~w(max_charge_bus_w max_discharge_bus_w)

  def rated_fidelity_declaration do
    slots =
      for direction <- ~w(charge discharge), into: %{} do
        name = "max_#{direction}_terminal_w"

        {name,
         %{
           "unit" => "W",
           "property" => name,
           "required" => false,
           "description" => "Continuous pack-terminal #{direction} power at the rated conditions."
         }}
      end

    fidelity_declaration()
    |> put_in(["model", "variant"], "rate_limited_energy_balance_v2")
    |> Map.put("validation_record", id() <> ".rate_limited_energy_balance_v2")
    |> update_in(["not_represented"], fn effects ->
      effects ++
        [
          %{
            "id" => "terminal_rating_variation",
            "description" =>
              "Continuous terminal ratings are constant with temperature, state of charge, pulse duration and voltage sag.",
            "properties" => ~w(pulse_rating voltage_sag),
            "conditions" => ~w(temperature state_of_charge pulse_duration)
          }
        ]
    end)
    |> update_in(["binding_parameters"], fn parameters ->
      Map.merge(Map.drop(parameters, ~w(charge_efficiency discharge_efficiency)), slots)
      |> Map.merge(
        Map.new(~w(charge discharge), fn direction ->
          name = direction <> "_efficiency"

          {"cell_" <> name,
           %{
             parameters[name]
             | "description" => "Cell-side #{direction} efficiency behind the pack terminals."
           }}
        end)
      )
    end)
  end

  # Continuation marks a zero-duration motion boundary. Retain the battery
  # configuration vocabulary for its positive-duration integration phases.
  @phases Orbital.MissionAnalysis.Resource.Model.phases() -- ["continuation"]

  defmodule Session do
    @moduledoc false
    @enforce_keys [:configuration, :generation_module, :generation_session]
    defstruct @enforce_keys ++
                [:known_parameters, :charge_limit, :discharge_limit, :circuit, storage: :energy]
  end

  # A sizing heuristic only. Actual generation, load coincidence, temperature
  # and storage history are resolved by replay before accepting a proposal.
  def screen_order(%Session{storage: :equivalent_circuit} = s, modes) do
    loads = for {_, mode} <- modes, do: mode["power_load_w"]
    phases = Map.values(s.configuration["phase_load_w"])

    with true <- loads != [] and phases != [],
         true <- Enum.all?(loads ++ phases, &(is_number(&1) and &1 >= 0 and &1 <= 1.0e12)),
         watts when is_number(watts) <-
           Circuit.initial_discharge_w(s.circuit, Circuit.initial(s.configuration)),
         true <- Enum.max(loads) + Enum.max(phases) > watts do
      :append
    else
      _ -> :after_paths
    end
  end

  def screen_order(%Session{storage: :energy}, _modes), do: :after_paths

  def prepare(asset, context, c) do
    unless is_map(c["generation"]),
      do: raise(ArgumentError, "explicit generation configuration required")

    provider =
      case c["generation"]["kind"] do
        kind when kind in ["constant", "piecewise_constant"] ->
          Orbital.MissionAnalysis.Resource.Generation.Declared

        "solar_array" ->
          Orbital.MissionAnalysis.Resource.Generation.SolarArray

        _ ->
          raise ArgumentError, "unsupported battery generation kind"
      end

    prepare_with_generation(asset, context, c, {provider, c["generation"]})
  end

  @doc "Prepare a battery with an explicitly trusted Generation provider; no module is loaded from JSON."
  def prepare_with_generation(asset, context, c, {provider, provider_config}) do
    {known, limits, circuit} =
      case c["storage"] do
        "equivalent_circuit" -> {true, %{}, Circuit.prepare(c)}
        _ -> energy_parameters(c)
      end

    if is_nil(circuit) and Circuit.direct?(c),
      do: raise(ArgumentError, "battery bus requires equivalent_circuit")

    unless is_map(c["phase_load_w"]) and Enum.all?(Map.keys(c["phase_load_w"]), &(&1 in @phases)),
      do: raise(ArgumentError, "invalid battery motion phase loads")

    Enum.each(c["phase_load_w"], fn {_, w} -> power!(w) end)

    unless Code.ensure_loaded?(provider) and
             Enum.all?([prepare: 3, boundaries: 1, evaluate: 2], fn {f, a} ->
               function_exported?(provider, f, a)
             end),
           do: raise(ArgumentError, "generation provider must implement Resource.Generation")

    with {:ok, generation_session, assumptions} when is_map(assumptions) <-
           provider.prepare(asset, context, provider_config) do
      if match?(%{direct: true}, circuit) !=
           match?(%{electrical: %{channels: [%{direct: true} | _]}}, generation_session),
         do:
           raise(
             ArgumentError,
             "battery bus requires direct electrical generation and equivalent_circuit"
           )

      assumptions =
        Orbital.Artifact.JsonSafety.normalize_input!(
          assumptions,
          "generation assumptions"
        )

      {:ok,
       %Session{
         configuration: c,
         storage: if(circuit, do: :equivalent_circuit, else: :energy),
         circuit: circuit,
         known_parameters: known,
         charge_limit: c["max_charge_bus_w"],
         discharge_limit: c["max_discharge_bus_w"],
         generation_module: provider,
         generation_session: generation_session
       },
       assumptions(
         circuit,
         Map.merge(c, %{
           "model" =>
             if(map_size(limits) == 0,
               do: "ideal_energy_balance_v1",
               else: "rate_limited_energy_balance_v2"
             ),
           "mode_load_field" => "power_load_w",
           "state_units" => %{
             "energy_wh" => "battery-side Wh",
             "unserved_wh" => "bus-side Wh",
             "curtailed_wh" => "bus-side Wh"
           },
           "generation_provider" => Orbital.Artifact.Identifier.of(provider),
           "generation_assumptions" => assumptions,
           "generation_scope" => "bus-side source power from the captured generation provider",
           "integration" =>
             "frozen midpoint source power per interval, with declared source boundaries; geometric crossings may remain between samples"
         })
       )}
    else
      {:error, reason} ->
        {:error, reason}

      _ ->
        raise ArgumentError,
              "invalid generation preparation result; JSON-safe assumptions map required"
    end
  end

  defp assumptions(nil, base), do: base

  defp assumptions(%{direct: true}, base) do
    assumptions(:circuit, base)
    |> Map.merge(%{
      "transfer_architecture" => "unregulated_battery_bus",
      "generation_scope" => "direct array, constant-power loads and ideal continuous shunt",
      "integration" =>
        "frozen midpoint illumination, interval-start temperatures, coupled terminal voltage and RC polarization"
    })
    |> put_in(["state_units", "shed_wh"], "bus Wh")
  end

  defp assumptions(_, base),
    do: %{
      base
      | "model" => "equivalent_circuit_v1",
        "state_units" => %{
          "soc" => "1",
          "polarization_v" => "cell V",
          "throughput_ah" => "pack Ah",
          "heat_j" => "J",
          "unserved_wh" => "bus Wh",
          "curtailed_wh" => "bus Wh"
        },
        "integration" =>
          "midpoint generation, interval-start temperature, exponential polarization and bounded limit splitting"
    }

  defp energy_parameters(c) do
    Support.fields!(
      c,
      ~w(initial_wh capacity_wh reserve_wh charge_efficiency discharge_efficiency phase_load_w generation) ++
        Map.keys(Map.take(c, @rate_keys)),
      "battery"
    )

    capacity =
      if c["capacity_wh"] == :null,
        do: 1.0e15,
        else: Arguments.positive!(c["capacity_wh"], "battery capacity")

    unless c["initial_wh"] == :null,
      do: Arguments.number!(c["initial_wh"], "initial battery energy", 0, capacity)

    unless c["reserve_wh"] == :null,
      do: Arguments.number!(c["reserve_wh"], "battery reserve", 0, capacity)

    for key <- ~w(charge_efficiency discharge_efficiency) do
      unless c[key] == :null, do: Arguments.number!(c[key], key, 1.0e-12, 1)
    end

    limits = Map.take(c, @rate_keys)
    Enum.each(limits, fn {_, value} -> power!(value) end)

    known =
      Enum.all?(
        ~w(capacity_wh initial_wh reserve_wh charge_efficiency discharge_efficiency),
        &(c[&1] != :null)
      ) and
        Enum.all?(limits, fn {_, value} -> value != :null end)

    {known, limits, nil}
  end

  def replay_deterministic?(%Session{
        generation_module: Orbital.MissionAnalysis.Resource.Generation.Declared
      }),
      do: true

  def replay_deterministic?(%Session{
        generation_module: Orbital.MissionAnalysis.Resource.Generation.SolarArray,
        generation_session: %{scene: scene}
      }),
      do: Orbital.Astro.Environment.Provider.deterministic?(scene)

  def replay_deterministic?(_), do: false

  def initial(%Session{generation_session: %{shadow: scene} = g} = s) do
    initial(%{s | generation_session: Map.delete(g, :shadow)})
    |> Map.put("shadowed_s", Map.new(scene.receivers, &{&1.id, 0.0}))
  end

  def initial(
        %Session{
          generation_module: Orbital.MissionAnalysis.Resource.Generation.SolarArray,
          generation_session: %{drives: drives}
        } = s
      ) do
    Map.put(
      initial(%{s | generation_session: nil}),
      "arrays",
      Orbital.MissionAnalysis.Resource.Generation.SolarArray.Drive.initial(drives)
    )
  end

  def initial(%Session{circuit: %{direct: true}, configuration: c}), do: Bus.initial(c)
  def initial(%Session{storage: :equivalent_circuit, configuration: c}), do: Circuit.initial(c)

  def initial(%Session{storage: :energy, configuration: c}),
    do: %{"energy_wh" => c["initial_wh"], "unserved_wh" => 0.0, "curtailed_wh" => 0.0}

  def search_boundaries(%Session{} = s, source) do
    if function_exported?(s.generation_module, :search_boundaries, 2),
      do: s.generation_module.search_boundaries(s.generation_session, source),
      else: {:ok, [], :null}
  end

  def boundaries(%Session{} = s), do: s.generation_module.boundaries(s.generation_session)

  def step(state, input, dt, session), do: step(state, input, dt, session, nil)

  @doc false
  def step(state, input, dt, %Session{} = session, light_sample) do
    case advance(state, input, dt, session, light_sample) do
      {:ok, next, result} when is_map_key(state, "shadowed_s") and dt > 0 ->
        panels = get_in(result.metrics, ["generation_evidence", "panels"]) || []

        times =
          Enum.reduce(panels, state["shadowed_s"], fn row, times ->
            if row["shadowed"], do: Map.update!(times, row["id"], &(&1 + dt)), else: times
          end)

        {:ok, Map.put(next, "shadowed_s", times), result}

      other ->
        other
    end
  end

  defp advance(state, input, dt, session, light_sample) do
    c = session.configuration
    load = get_in(input, [:mode, "parameters", "power_load_w"])
    phase = c["phase_load_w"][input.phase]

    if match?(%{mode: %{"parameters" => %{"sheddable_w" => _}}}, input) and
         not match?(%{direct: true}, session.circuit),
       do: raise(ArgumentError, "sheddable_w requires battery bus")

    cond do
      not session.known_parameters ->
        {:ok, state,
         Result.build(
           [
             %CheckResult{
               id: "battery_parameters",
               status: :unknown,
               details: %{"reason" => "battery_parameter_unknown"}
             }
           ],
           %{}
         )}

      dt == 0 and session.storage == :equivalent_circuit ->
        Circuit.step(
          state,
          session.circuit,
          Map.get(input, :battery_temperature_k, session.circuit.temperature),
          0.0,
          0.0
        )

      dt == 0 ->
        result(state, state["energy_wh"], state["energy_wh"], %{}, c)

      load in [nil, :null] or phase in [nil, :null] ->
        {:ok, state,
         Result.build(
           [
             %CheckResult{
               id: "battery_inputs",
               status: :unknown,
               details: %{"reason" => "mode_phase_or_generation_power_unknown"}
             }
           ],
           %{}
         )}

      true ->
        power!(load)

        input =
          if is_map_key(state, "arrays"),
            do: Map.merge(input, %{arrays: state["arrays"], duration_s: dt}),
            else: input

        generation =
          if light_sample do
            Orbital.MissionAnalysis.Resource.Generation.SolarArray.evaluate(
              input,
              session.generation_session,
              light_sample
            )
          else
            session.generation_module.evaluate(input, session.generation_session)
          end

        case generation do
          {:ok, {:battery_bus, channels}, metrics} ->
            Bus.step(state, session, input, dt, channels, metrics, load, phase)

          {:ok, generation, metrics} when is_map(metrics) ->
            Arguments.number!(generation, "generation bus power", 0, 1.0e12)

            case session.storage do
              :energy ->
                balance(state, load, phase, generation, metrics, dt, session)

              :equivalent_circuit ->
                temp = Map.get(input, :battery_temperature_k, session.circuit.temperature)

                {:ok, next, result} =
                  Circuit.step(state, session.circuit, temp, generation - load - phase, dt)

                {arrays, metrics} = Map.pop(metrics, "arrays")

                next =
                  if is_map(arrays) and Result.outcome(result) != :unknown,
                    do: Map.put(next, "arrays", arrays),
                    else: next

                evidence = %{
                  "load_w" => load + phase,
                  "generation_w" => generation,
                  "generation_evidence" => metrics
                }

                {:ok, next, %{result | metrics: Map.merge(evidence, result.metrics)}}
            end

          {:unknown, reason} ->
            {:ok, state,
             Result.build(
               [
                 %CheckResult{
                   id: "generation_inputs",
                   status: :unknown,
                   details: %{"reason" => inspect(reason)}
                 }
               ],
               %{}
             )}

          {:error, reason} ->
            {:error, reason}

          _ ->
            raise ArgumentError, "invalid generation provider result"
        end
    end
  end

  @doc "Minimum energy, its epoch, ending energy and credited seconds for chronological phase bounds."
  def reserve_bound(
        %Session{generation_session: %{electrical: %{bound_peak: peak}} = solar},
        _,
        _,
        _
      )
      when peak == :unknown or is_map_key(solar, :drives) or is_map_key(solar, :shadow),
      do: :unknown

  def reserve_bound(%Session{storage: :equivalent_circuit}, _, _, _), do: :unknown

  def reserve_bound(%Session{storage: :energy} = session, phases, sunlit_runs, start) do
    {_, result} =
      phase_bounds(session, phases, sunlit_runs, start, session.configuration["initial_wh"])

    result
  end

  @doc """
  Transfer a lower bound on charge through ordered phases and disjoint lit runs.
  Returns each phase's input, minimum and output, and the route minimum, epoch,
  ending energy and credited sunlight duration. Each signed power interval clips
  at capacity before the next interval, including within a single phase.
  """
  def phase_bounds(
        %Session{generation_session: %{electrical: %{bound_peak: peak}} = solar},
        _,
        _,
        _,
        _
      )
      when peak == :unknown or is_map_key(solar, :drives) or is_map_key(solar, :shadow),
      do: :unknown

  def phase_bounds(%Session{storage: :equivalent_circuit}, _, _, _, _), do: :unknown

  def phase_bounds(%Session{storage: :energy} = session, phases, runs, start, initial) do
    {rows, {_, result}} =
      Enum.map_reduce(phases, {runs, {initial, start, initial, 0.0}}, fn phase,
                                                                         {runs,
                                                                          {low, epoch, energy,
                                                                           lit}} ->
        first = phase["starts_at_s"]
        last = phase["ends_at_s"]
        runs = Enum.drop_while(runs, fn {_, b} -> b <= first end)
        state = {energy, first, energy, 0.0}

        {transfers, phase} = Map.pop(phase, :transfers)

        {minimum, at, ending, seconds} =
          if transfers do
            transfer_bound(transfers, energy)
          else
            integrate(
              runs,
              first,
              last,
              phase["load_w"],
              phase["minimum_lit_generation_w"],
              session,
              state
            )
          end

        row =
          Map.merge(phase, %{
            "start_lower_energy_wh" => energy,
            "lower_energy_wh" => minimum,
            "minimum_at_s" => at,
            "end_lower_energy_wh" => ending,
            "credited_sunlight_s" => seconds
          })

        {row,
         {runs,
          {min(low, minimum), if(minimum < low, do: at, else: epoch), ending, lit + seconds}}}
      end)

    {rows, result}
  end

  # A sequence of capacity-clipped increments maps x to min(x + delta,
  # ceiling). Track the smallest prefix of each term and where it occurred.
  # Omitting the zero floor is conservative. The reserve check requires
  # positive charge throughout before a transfer can support a booking.
  @doc false
  def transfer(%Session{generation_session: %{electrical: %{bound_peak: peak}} = solar}, _)
      when peak == :unknown or is_map_key(solar, :drives) or is_map_key(solar, :shadow),
      do: :unknown

  def transfer(%Session{storage: :equivalent_circuit}, _), do: :unknown

  def transfer(%Session{storage: :energy} = session, start) do
    cap = session.configuration["capacity_wh"]
    {0.0, 0.0, start, cap, cap, start}
  end

  @doc false
  def extend_transfer(_, _, _, _, %Session{
        generation_session: %{electrical: %{bound_peak: peak}} = solar
      })
      when peak == :unknown or is_map_key(solar, :drives) or is_map_key(solar, :shadow),
      do: :unknown

  def extend_transfer(_, _, _, _, %Session{storage: :equivalent_circuit}), do: :unknown

  def extend_transfer(
        transfer,
        input,
        a,
        b,
        %Session{storage: :energy} = session
      ) do
    case session.generation_module.evaluate(input, session.generation_session) do
      {:ok, watts, _} when is_number(watts) and watts >= 0 and watts <= 1.0e12 ->
        extend_watts(transfer, input, a, b, session, watts)

      _ ->
        :unknown
    end
  end

  @doc false
  def extend_watts({delta, least, at, ceiling, low, epoch}, input, a, b, session, watts) do
    load = input.mode["parameters"]["power_load_w"]
    net = watts - load - session.configuration["phase_load_w"][input.phase]
    {_, rate} = storage_power(net, session)
    increment = rate * (b - a) / 3600
    delta = delta + increment
    ceiling = min(session.configuration["capacity_wh"], ceiling + increment)

    {:ok,
     {delta, min(least, delta), if(delta < least, do: b, else: at), ceiling, min(low, ceiling),
      if(ceiling < low, do: b, else: epoch)}}
  end

  defp transfer_bound(transfers, energy) do
    Enum.reduce(transfers, nil, fn {delta, least, at, ceiling, low, epoch}, acc ->
      {minimum, time} = min({energy + least, at}, {low, epoch})
      ending = min(energy + delta, ceiling)

      case acc do
        nil ->
          {minimum, time, ending, 0.0}

        {old, t, last, _} ->
          {min(minimum, old), if(minimum < old, do: time, else: t), min(last, ending), 0.0}
      end
    end)
  end

  defp integrate([{a, b} | tail], t, last, load, watts, session, state)
       when a < last and watts > 0 do
    left = max(t, a)
    right = min(last, b)
    state = advance_bound(state, -load, t, left, 0, session)
    state = advance_bound(state, watts - load, left, right, right - left, session)
    integrate(tail, right, last, load, watts, session, state)
  end

  defp integrate(_, t, last, load, _, session, state),
    do: advance_bound(state, -load, t, last, 0, session)

  defp advance_bound({low, epoch, energy, lit}, net, a, b, credit, session) do
    {_, rate} = storage_power(net, session)
    next = max(0.0, min(session.configuration["capacity_wh"], energy + rate * (b - a) / 3600))
    {min(low, next), if(next < low, do: b, else: epoch), next, lit + credit}
  end

  # Limit bus power and convert it to signed stored-energy rate in watts.
  defp storage_power(net, session) do
    c = session.configuration

    available =
      cond do
        is_number(session.charge_limit) and net > session.charge_limit ->
          session.charge_limit

        is_number(session.discharge_limit) and -net > session.discharge_limit ->
          -session.discharge_limit

        true ->
          net
      end

    battery_power =
      if available >= 0,
        do: available * c["charge_efficiency"],
        else: available / c["discharge_efficiency"]

    {available, battery_power}
  end

  defp balance(state, load, phase, generation, generation_metrics, dt, session) do
    c = session.configuration
    net = generation - load - phase

    {available, battery_power} = storage_power(net, session)
    raw = state["energy_wh"] + battery_power * dt / 3600
    energy = max(0.0, min(c["capacity_wh"], raw))

    next = %{
      "energy_wh" => energy,
      "unserved_wh" =>
        state["unserved_wh"] + max(0.0, available - net) * dt / 3600 +
          max(0.0, -raw) * c["discharge_efficiency"],
      "curtailed_wh" =>
        state["curtailed_wh"] + max(0.0, net - available) * dt / 3600 +
          max(0.0, raw - c["capacity_wh"]) / c["charge_efficiency"]
    }

    {next, generation_metrics} =
      if is_map_key(state, "arrays") do
        {arrays, metrics} = Map.pop!(generation_metrics, "arrays")
        {Map.put(next, "arrays", arrays), metrics}
      else
        {next, generation_metrics}
      end

    crossing =
      cond do
        state["energy_wh"] < c["reserve_wh"] ->
          0.0

        raw < c["reserve_wh"] ->
          (state["energy_wh"] - c["reserve_wh"]) * 3600 / -battery_power

        true ->
          :null
      end

    result(
      next,
      min(state["energy_wh"], energy),
      min(state["energy_wh"], raw),
      %{
        "load_w" => load + phase,
        "generation_w" => generation,
        "generation_evidence" => generation_metrics,
        "battery_power_w" => battery_power,
        "reserve_crossing_offset_s" => crossing
      },
      c,
      discharge_check(session.discharge_limit, net)
    )
  end

  defp discharge_check(nil, _), do: []

  defp discharge_check(limit, net) do
    margin = limit - max(0, -net)

    [
      %CheckResult{
        id: "battery_discharge_power",
        status: if(margin >= 0, do: :supported, else: :violated),
        margin: margin,
        margin_unit: "W"
      }
    ]
  end

  defp result(next, lowest, supply, metrics, c, extra \\ []) do
    checks =
      for {id, margin} <- [
            {"battery_reserve", lowest - c["reserve_wh"]},
            {"battery_energy_supply", supply}
          ] do
        %CheckResult{
          id: id,
          status:
            if(margin >= 0) do
              :supported
            else
              :violated
            end,
          margin: margin,
          margin_unit: "Wh"
        }
      end

    {:ok, next, Result.build(checks ++ extra, metrics)}
  end

  defp power!(:null), do: :null
  defp power!(w), do: Arguments.number!(w, "battery bus power", 0, 1.0e12)
end
