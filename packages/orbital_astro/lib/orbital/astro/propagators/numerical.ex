defmodule Orbital.Astro.Propagators.Numerical do
  @moduledoc """
  Composable Cartesian propagation. A configuration binds a scenario, ordered
  force specifications and an interval integrator. See the package's numerical
  propagation guide for the indexed fleet and checkpoint contracts.
  """
  alias Orbital.Astro.Scenario
  alias Orbital.Astro.Propagators.ManeuverPlan
  alias Orbital.Astro.ForceModels.Force

  alias Orbital.Astro.Propagators.Numerical.{
    DenseEphemeris,
    DOP853,
    RK4,
    Samples,
    StateArc,
    Stepper,
    Variational
  }

  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, Trajectory, Vector3}

  @limits %{states: 8192, configurations: 4096, work: 4096, output_epochs: 65536}
  def limits, do: @limits

  def descriptor(%Scenario{central_body: body, initial_state: state}) do
    %{
      version: 2,
      central_body: body,
      origin: body.name,
      frame: state.frame,
      time_scale: state.epoch.scale,
      units: {:km, :km_s, :s}
    }
  end

  def validate_descriptor(%{
        version: 2,
        central_body: %CentralBody{name: origin},
        origin: origin,
        frame: %Frame{center: origin, orientation: :j2000},
        time_scale: scale,
        units: {:km, :km_s, :s}
      })
      when scale in [:tdb, :tai, :utc], do: :ok

  def validate_descriptor(_), do: {:error, :invalid_descriptor}

  def propagate(%Scenario{} = scenario, forces, integrator \\ {RK4, []}) do
    state_arc(scenario, forces, integrator, :uniform)
  end

  @doc "Samples a state-only arc at sorted elapsed seconds, retaining duplicate epochs."
  def propagate_at(%Scenario{} = scenario, forces, integrator, times) do
    with :ok <- bounded(times, @limits.output_epochs),
         :ok <- validate_offsets(times, scenario.duration_s),
         do: state_arc(scenario, forces, integrator, times)
  end

  @doc false
  def reference(scenario, forces, integrator, times) do
    with :ok <- if(times == :uniform, do: :ok, else: bounded(times, @limits.output_epochs)),
         :ok <- if(times == :uniform, do: :ok, else: validate_offsets(times, scenario.duration_s)),
         do: state_arc(scenario, forces, integrator, times, &StateArc.scalar/4)
  end

  defp state_arc(scenario, forces, integrator, times, collect \\ &StateArc.collect/4) do
    desc = descriptor(scenario)

    with :ok <- validate_descriptor(desc),
         {:ok, row} <-
           prepare(%{scenario: scenario, forces: forces, integrator: integrator}, desc),
         :ok <- validate_state(scenario.initial_state, desc),
         {:ok, plan} <- ManeuverPlan.prepare(scenario),
         {:ok, states, last} <- collect.(times, scenario, row, plan) do
      {:ok,
       %Trajectory{
         scenario_id: scenario.id,
         states: states,
         assumptions:
           Map.merge(
             Map.merge(
               if(scenario.maneuvers == [],
                 do: %{},
                 else: ManeuverPlan.maneuver_assumptions(plan)
               ),
               DenseEphemeris.assumptions(last)
             ),
             %{
               descriptor: desc,
               forces: row.descriptions,
               integrator: integrator,
               controller: last.controller
             }
           )
       }}
    else
      {:error, reason, _} -> {:error, reason}
      error -> error
    end
  end

  @doc "Propagate a labelled Cartesian square root, optionally adding stochastic acceleration and parameter walks."
  def propagate_covariance(scenario, forces, integrator, seed, opts \\ []),
    do: __MODULE__.Covariance.propagate(scenario, forces, integrator, seed, opts)

  @doc "Evaluate covariance at elapsed seconds using a retained dense ephemeris."
  def covariance_at(result, elapsed_s), do: __MODULE__.Covariance.at(result, elapsed_s)

  @doc "Propagates Cartesian state and row-major state/parameter Jacobians at each output epoch."
  def propagate_variational(%Scenario{} = s, forces, integrator, opts) do
    variational(s, forces, integrator, opts, :uniform)
  end

  @doc "Samples a single variational arc at sorted elapsed seconds, retaining duplicate outputs."
  def propagate_variational_at(%Scenario{} = s, forces, integrator, times, opts \\ []) do
    with :ok <- validate_offsets(times, s.duration_s),
         do: variational(s, forces, integrator, opts, times)
  end

  defp validate_offsets(times, duration) when is_list(times) and times != [] do
    Enum.reduce_while(times, -1, fn t, prev ->
      if Orbital.Foundation.Arguments.finite_number?(t) and t >= 0 and t <= duration and t >= prev,
        do: {:cont, t},
        else: {:halt, :invalid}
    end)
    |> case do
      :invalid -> {:error, :invalid_sample_offsets}
      _ -> :ok
    end
  end

  defp validate_offsets(_, _), do: {:error, :invalid_sample_offsets}

  @doc false
  def covariance_variational_at(s, forces, integrator, opts, times, anchors),
    do: variational(s, forces, integrator, opts, times, anchors)

  defp variational(s, forces, integrator, opts, grid, anchors \\ :all) do
    desc = descriptor(s)

    with true <- Keyword.keyword?(opts) and Keyword.keys(opts) -- [:parameters, :partials] == [],
         :ok <- validate_descriptor(desc),
         config = Map.merge(Map.new(opts), %{scenario: s, forces: forces, integrator: integrator}),
         {:ok, row} <- prepare(config, desc, true),
         {:ok, width} <- Variational.width(row.parameters),
         :ok <-
           Variational.budget(
             if(grid == :uniform, do: row.last_index + 1, else: length(grid)) * 6 * width
           ),
         {:ok, plan} <- ManeuverPlan.prepare(s, row.parameters),
         cursor = Samples.augmented_initial(s, row.integrator, width - 6, row.parameters, plan),
         times =
           if(grid == :uniform,
             do: Scenario.sample_times(s.duration_s, s.output_step_s, :stream),
             else: grid
           ),
         {:ok, states, matrices, last} <-
           Samples.collect_augmented(times, cursor, row.rhs, elem(row.integrator, 0), anchors) do
      assumptions =
        Map.merge(
          Map.merge(
            if(plan, do: ManeuverPlan.maneuver_assumptions(plan), else: %{}),
            DenseEphemeris.assumptions(last)
          ),
          %{
            descriptor: desc,
            forces: row.descriptions,
            integrator: integrator,
            controller: last.controller,
            partials: row.methods
          }
        )

      {:ok,
       %{
         trajectory: %Trajectory{scenario_id: s.id, states: states, assumptions: assumptions},
         parameters: row.parameters,
         stm: matrices
       }}
    else
      false -> {:error, :invalid_options}
      {:error, reason, _} -> {:error, reason}
      error -> error
    end
  end

  @doc """
  Runs ordered {state index, configuration index, first sample, sample count}
  work. Indices are zero based. Continuations are keyed by work position.
  """
  def propagate_many(desc, configs, states, work, opts \\ []) do
    with :ok <- validate_descriptor(desc),
         :ok <- validate_options(opts),
         :ok <- bounded(configs, @limits.configurations),
         :ok <- bounded(states, @limits.states),
         :ok <- bounded(work, @limits.work),
         :ok <- table_shapes(configs, states),
         :ok <- validate_work(work, length(configs), length(states)),
         :ok <- validate_checkpoints(opts, length(work)),
         {:ok, plans} <- plan_table(opts, length(work)),
         augmented = Keyword.get(opts, :outputs) == [:state, :stm],
         :ok <- matrix_budget(augmented, configs, work) do
      rows =
        configs
        |> Enum.map(fn config ->
          prepare_fleet(
            if(plans, do: Map.put(config, :per_item_plans, true), else: config),
            desc,
            augmented
          )
        end)
        |> List.to_tuple()

      state_table = List.to_tuple(states)
      checkpoints = Keyword.get(opts, :checkpoints, %{})

      results =
        work
        |> Enum.with_index()
        |> Enum.map(fn {{si, ci, first, count}, i} ->
          run(
            select_plan(elem(rows, ci), plans, i),
            elem(state_table, si),
            desc,
            first,
            count,
            Map.get(checkpoints, i)
          )
        end)

      {:ok, results}
    end
  end

  defp plan_table(opts, n) do
    case {Keyword.fetch(opts, :plans), Keyword.fetch(opts, :plan_indices)} do
      {:error, :error} ->
        {:ok, nil}

      {{:ok, plans}, {:ok, indices}} ->
        with :ok <- bounded(plans, @limits.work),
             :ok <- bounded(indices, n),
             true <- length(indices) == n,
             size = length(plans),
             true <- Enum.all?(indices, &(is_integer(&1) and &1 >= 0 and &1 < size)) do
          {:ok, {List.to_tuple(plans), List.to_tuple(indices)}}
        else
          _ -> {:error, :invalid_plan_table}
        end

      _ ->
        {:error, :invalid_plan_table}
    end
  end

  defp select_plan(row, nil, _), do: row
  defp select_plan({:error, _} = err, _, _), do: err

  defp select_plan({:ok, row}, {plans, indices}, i) do
    case elem(plans, elem(indices, i)) do
      %{maneuvers: burns, wet_mass_kg: wet, dry_mass_kg: dry} = plan
      when is_list(burns) and is_number(wet) and is_number(dry) and wet >= dry and dry >= 0 and
             wet > 0 ->
        sc = %{row.scenario.spacecraft | dry_mass_kg: dry, propellant_mass_kg: wet - dry}

        binding =
          :crypto.hash(:sha256, :erlang.term_to_binary({row.binding, plan}, [:deterministic]))

        scenario = %{row.scenario | spacecraft: sc, maneuvers: burns}

        rhs =
          if burns == [] do
            Orbital.Astro.Propagators.BurnDynamics.segment(
              row.rhs,
              %{burn: nil, time: 0, mass: wet, flow: 0, dm: %{}},
              row.parameters
            )
          else
            row.rhs
          end

        {:ok, %{row | scenario: scenario, rhs: rhs, binding: binding}}

      _ ->
        {:error, :invalid_maneuver_plan}
    end
  end

  defp matrix_budget(false, _, _), do: :ok

  defp matrix_budget(true, configs, work) do
    widths = Enum.map(configs, &Variational.width(Map.get(&1, :parameters, [])))

    if Enum.all?(widths, &match?({:ok, _}, &1)) do
      table = widths |> Enum.map(&elem(&1, 1)) |> List.to_tuple()

      Variational.budget(
        Enum.reduce(work, 0, fn {_, i, _, count}, sum -> sum + 6 * elem(table, i) * count end)
      )
    else
      {:error, :invalid_parameter_layout}
    end
  end

  defp prepare(row, desc, augmented \\ false)

  defp prepare(
         %{scenario: %Scenario{} = s, forces: specs, integrator: {module, config}} = row,
         desc,
         augmented
       ) do
    with :ok <- validate_template(s, desc),
         true <-
           is_number(s.duration_s) and s.duration_s >= 0 and is_number(s.output_step_s) and
             s.output_step_s > 0,
         {:ok, last_index} <-
           Scenario.last_sample_index(s.duration_s, s.output_step_s) |> check_index(),
         {:ok, controller} <- controller(module, config),
         {:ok, forces} <-
           Force.prepare_all(specs, s, if(augmented, do: :partials, else: :acceleration)),
         {:ok, rhs, methods} <- dynamics(augmented, module, forces, row) do
      descriptions = Enum.map(forces, fn {m, p} -> m.describe(p) end)
      binding_row = %{row | forces: Force.binding_specs(specs, forces)}

      {:ok,
       %{
         scenario: s,
         integrator: {module, controller},
         rhs:
           Orbital.Astro.Propagators.Numerical.KnownBreaks.attach(
             switching_rhs(module, controller, forces, rhs),
             forces
           ),
         methods: methods,
         parameters: Map.get(row, :parameters, []),
         descriptions: descriptions,
         prepared_forces: forces,
         last_index: last_index,
         span_checks:
           Enum.filter(forces, fn {m, _} -> function_exported?(m, :validate_span, 3) end),
         binding:
           :crypto.hash(
             :sha256,
             :erlang.term_to_binary(
               if(augmented,
                 do: {desc, binding_row, descriptions, :stm, methods},
                 else: {desc, binding_row, descriptions}
               ),
               [:deterministic]
             )
           )
       }}
    else
      false -> {:error, :configuration_mismatch}
      error -> error
    end
  rescue
    ArithmeticError -> {:error, :invalid_configuration}
  end

  defp prepare(_, _, _), do: {:error, :invalid_configuration}

  defp switching_rhs(DOP853, %{settings: %{locate_contacts: true}}, forces, rhs) do
    case Enum.filter(forces, fn {m, _} -> function_exported?(m, :switching_margins, 3) end) do
      [] -> rhs
      switches -> {rhs, switches}
    end
  end

  defp switching_rhs(_, _, _, rhs), do: rhs

  defp dynamics(augmented, module, forces, row) do
    with {:ok, rhs, methods} <- base_dynamics(augmented, module, forces, row) do
      if (row.scenario.maneuvers != [] or Map.get(row, :per_item_plans, false)) and
           Enum.any?(forces, fn {m, _} -> function_exported?(m, :reference_mass_kg, 1) end) do
        build = fn fs, ps ->
          base_dynamics(augmented, module, fs, Map.put(row, :parameters, ps))
        end

        with {:ok, bound} <-
               Orbital.Astro.Propagators.BurnDynamics.mass_dynamics(
                 forces,
                 Map.get(row, :parameters, []),
                 build
               ),
             do: {:ok, bound, methods}
      else
        {:ok, rhs, methods}
      end
    end
  end

  defp base_dynamics(false, _, forces, _), do: {:ok, Force.compile(forces), nil}

  defp base_dynamics(true, module, forces, row) when module in [RK4, DOP853],
    do:
      Variational.compile(
        forces,
        Map.get(row, :parameters, []),
        Map.get(row, :partials, :analytic)
      )

  defp base_dynamics(true, module, _, _), do: {:error, {:unsupported_output, {:stm, module}}}

  defp validate_template(
         %Scenario{
           spacecraft: %Orbital.Foundation.Spacecraft{},
           central_body: body,
           initial_state: %StateVector{} = state,
           maneuvers: burns
         },
         %{central_body: body} = desc
       )
       when is_list(burns) do
    validate_state(state, desc)
  end

  defp validate_template(_, _), do: {:error, :configuration_mismatch}

  defp check_index(i) when i <= 0xFFFF_FFFF, do: {:ok, i}
  defp check_index(_), do: {:error, :sample_index_overflow}

  defp prepare_fleet(row, desc, augmented) do
    with {:ok, %{integrator: {module, config}} = prepared} <- prepare(row, desc, augmented) do
      if function_exported?(module, :validate_fleet, 1) do
        with :ok <- module.validate_fleet(config), do: {:ok, prepared}
      else
        {:ok, prepared}
      end
    end
  end

  defp controller(module, config) when is_atom(module) do
    with {:module, _} <- Code.ensure_loaded(module),
         true <-
           (function_exported?(module, :advance, 4) or Stepper.implemented?(module)) and
             function_exported?(module, :prepare, 1) do
      module.prepare(config)
    else
      _ -> {:error, :invalid_integrator}
    end
  end

  defp controller(_, _), do: {:error, :invalid_integrator}

  defp run({:error, reason}, _, _, _, _, _), do: {:error, reason, nil}

  defp run({:ok, row}, state, desc, first, count, checkpoint) do
    with :ok <- validate_state(state, desc),
         true <- first + count - 1 <= row.last_index,
         scenario = %{row.scenario | initial_state: state},
         :ok <-
           validate_spans(row.span_checks, Epoch.to_seconds(state.epoch), scenario.duration_s),
         {:ok, plan} <- ManeuverPlan.prepare(scenario, row.parameters),
         {:ok, start} <- resume(checkpoint, row, state, scenario, first, plan) do
      times =
        Stream.map(first..(first + count - 1), fn i ->
          Scenario.sample_offset(i, row.last_index, scenario.duration_s, scenario.output_step_s)
        end)

      collected =
        if row.methods do
          Samples.collect_augmented(times, start, row.rhs, elem(row.integrator, 0), :all)
        else
          Samples.collect_times(times, start, row.rhs, elem(row.integrator, 0))
        end

      case collected do
        {:ok, states, matrices, last} ->
          {:ok,
           %{
             states: states,
             stm: matrices,
             parameters: row.parameters,
             partials: row.methods,
             checkpoint: checkpoint(row, state, last)
           }}

        {:ok, states, last} ->
          {:ok, %{states: states, stm: nil, checkpoint: checkpoint(row, state, last)}}

        {:error, reason, last} ->
          {:error, reason, checkpoint(row, state, last)}
      end
    else
      false -> {:error, :sample_out_of_range, nil}
      {:error, reason} -> {:error, reason, nil}
    end
  end

  defp validate_spans([], _, _), do: :ok

  defp validate_spans([{m, p} | rest], start, duration) do
    with :ok <- m.validate_span(p, start, start + duration),
         do: validate_spans(rest, start, duration)
  end

  defp resume(nil, %{methods: methods} = row, _, scenario, 0, plan) when is_list(methods),
    do:
      {:ok,
       Samples.augmented_initial(
         scenario,
         row.integrator,
         length(row.parameters),
         row.parameters,
         plan
       )}

  defp resume(nil, row, _, scenario, 0, plan),
    do: {:ok, Samples.initial(scenario, row.integrator, plan)}

  defp resume(
         %{binding: binding, origin: state, cursor: %{index: i} = cursor, digest: digest},
         %{binding: binding},
         state,
         _,
         first,
         _plan
       )
       when i + 1 == first do
    if checkpoint_digest(binding, state, cursor) == digest,
      do: {:ok, cursor},
      else: {:error, :checkpoint_mismatch}
  end

  defp resume(_, _, _, _, _, _), do: {:error, :checkpoint_mismatch}
  defp checkpoint(_, _, %{index: -1}), do: nil

  defp checkpoint(row, state, cursor),
    do: %{
      binding: row.binding,
      origin: state,
      cursor: cursor,
      digest: checkpoint_digest(row.binding, state, cursor)
    }

  defp checkpoint_digest(binding, state, cursor),
    do: :crypto.hash(:sha256, :erlang.term_to_binary({binding, state, cursor}, [:deterministic]))

  @doc false
  def validate_state(
        %StateVector{
          frame: frame,
          epoch: %Epoch{scale: scale, seconds: t} = epoch,
          position_km: r,
          velocity_km_s: v
        },
        %{frame: frame, time_scale: scale}
      )
      when t in -9_223_372_036_854_775_808..9_223_372_036_854_775_807 do
    if Epoch.valid?(epoch) and Vector3.valid?(r) and Vector3.valid?(v),
      do: :ok,
      else: {:error, :invalid_state}
  end

  def validate_state(%StateVector{}, _), do: {:error, :state_descriptor_mismatch}
  def validate_state(_, _), do: {:error, :invalid_state}

  defp table_shapes(configs, states) do
    if Enum.all?(
         configs,
         &match?(%{scenario: %Scenario{}, forces: [_ | _], integrator: {_, _}}, &1)
       ) and Enum.all?(states, &match?(%StateVector{}, &1)),
       do: :ok,
       else: {:error, :invalid_table}
  end

  defp validate_work(work, nconfig, nstate) do
    Enum.reduce_while(work, 0, fn
      {si, ci, first, count}, total
      when is_integer(si) and si >= 0 and si < nstate and is_integer(ci) and ci >= 0 and
             ci < nconfig and is_integer(first) and first >= 0 and first <= 0xFFFF_FFFF and
             is_integer(count) and count > 0 ->
        if total + count <= @limits.output_epochs,
          do: {:cont, total + count},
          else: {:halt, {:error, :batch_limit}}

      _, _ ->
        {:halt, {:error, :invalid_work}}
    end)
    |> case do
      n when is_integer(n) -> :ok
      error -> error
    end
  end

  @doc false
  def bounded([], _), do: :ok
  def bounded([_ | rest], n) when n > 0, do: bounded(rest, n - 1)
  def bounded([_ | _], 0), do: {:error, :batch_limit}
  def bounded(_, _), do: {:error, :invalid_table}

  defp validate_options(opts) when is_list(opts) do
    if Keyword.keyword?(opts) and
         Keyword.keys(opts) -- [:outputs, :checkpoints, :plans, :plan_indices] == [] do
      case Keyword.get(opts, :outputs, [:state]) do
        outputs when outputs in [[:state], [:state, :stm]] ->
          :ok

        outputs when is_list(outputs) ->
          {:error, {:unsupported_output, Enum.find(outputs, &(&1 != :state))}}

        _ ->
          {:error, :invalid_outputs}
      end
    else
      {:error, :invalid_options}
    end
  end

  defp validate_options(_), do: {:error, :invalid_options}

  defp validate_checkpoints(opts, n) do
    checkpoints = Keyword.get(opts, :checkpoints, %{})

    if is_map(checkpoints) and map_size(checkpoints) <= n and
         Enum.all?(Map.keys(checkpoints), &(is_integer(&1) and &1 >= 0 and &1 < n)),
       do: :ok,
       else: {:error, :invalid_checkpoints}
  end
end
