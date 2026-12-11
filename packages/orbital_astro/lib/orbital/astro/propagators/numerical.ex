defmodule Orbital.Astro.Propagators.Numerical do
  @moduledoc """
  Composable Cartesian propagation. A configuration binds a scenario, ordered
  force specifications and an interval integrator. See the package's numerical
  propagation guide for the indexed fleet and checkpoint contracts.
  """
  alias Orbital.Astro.Scenario
  alias Orbital.Astro.Propagators.ManeuverSupport
  alias Orbital.Astro.ForceModels.Force
  alias Orbital.Astro.Propagators.Numerical.{DenseEphemeris, RK4, Samples, Stepper}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, Trajectory, Vector3}

  @limits %{states: 8192, configurations: 4096, work: 4096, output_epochs: 65536}
  def limits, do: @limits

  def descriptor(%Scenario{central_body: body, initial_state: state}) do
    %{
      version: 1,
      central_body: body,
      origin: body.name,
      frame: state.frame,
      time_scale: state.epoch.scale,
      units: {:km, :km_s, :s}
    }
  end

  def validate_descriptor(%{
        version: 1,
        central_body: %CentralBody{name: origin},
        origin: origin,
        frame: %Frame{center: origin, orientation: :j2000},
        time_scale: scale,
        units: {:km, :km_s, :s}
      })
      when scale in [:tdb, :tai, :utc], do: :ok

  def validate_descriptor(_), do: {:error, :invalid_descriptor}

  def propagate(%Scenario{} = scenario, forces, integrator \\ {RK4, []}) do
    desc = descriptor(scenario)

    with :ok <- validate_descriptor(desc),
         {:ok, row} <-
           prepare(%{scenario: scenario, forces: forces, integrator: integrator}, desc),
         :ok <- validate_state(scenario.initial_state, desc),
         :ok <- ManeuverSupport.validate_scalar_maneuvers(scenario, nil),
         {:ok, states, last} <- Samples.collect(scenario, row.rhs, row.integrator) do
      {:ok,
       %Trajectory{
         scenario_id: scenario.id,
         states: states,
         assumptions:
           Map.merge(DenseEphemeris.assumptions(last), %{
             descriptor: desc,
             forces: row.descriptions,
             integrator: integrator,
             controller: last.controller
           })
       }}
    else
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
         :ok <- validate_checkpoints(opts, length(work)) do
      rows = configs |> Enum.map(&prepare_fleet(&1, desc)) |> List.to_tuple()
      state_table = List.to_tuple(states)
      checkpoints = Keyword.get(opts, :checkpoints, %{})

      results =
        work
        |> Enum.with_index()
        |> Enum.map(fn {{si, ci, first, count}, i} ->
          run(elem(rows, ci), elem(state_table, si), desc, first, count, Map.get(checkpoints, i))
        end)

      {:ok, results}
    end
  end

  defp prepare(
         %{scenario: %Scenario{} = s, forces: specs, integrator: {module, config}} = row,
         desc
       ) do
    with :ok <- validate_template(s, desc),
         true <-
           is_number(s.duration_s) and s.duration_s >= 0 and is_number(s.output_step_s) and
             s.output_step_s > 0,
         {:ok, last_index} <-
           Scenario.last_sample_index(s.duration_s, s.output_step_s) |> check_index(),
         {:ok, controller} <- controller(module, config),
         {:ok, forces} <- Force.prepare_all(specs, s) do
      descriptions = Enum.map(forces, fn {m, p} -> m.describe(p) end)

      {:ok,
       %{
         scenario: s,
         integrator: {module, controller},
         rhs: Force.compile(forces),
         descriptions: descriptions,
         last_index: last_index,
         binding:
           :crypto.hash(
             :sha256,
             :erlang.term_to_binary({desc, row, descriptions}, [:deterministic])
           )
       }}
    else
      false -> {:error, :configuration_mismatch}
      error -> error
    end
  rescue
    ArithmeticError -> {:error, :invalid_configuration}
  end

  defp prepare(_, _), do: {:error, :invalid_configuration}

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

  defp prepare_fleet(row, desc) do
    with {:ok, %{integrator: {module, config}} = prepared} <- prepare(row, desc) do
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
         :ok <- ManeuverSupport.validate_scalar_maneuvers(scenario, nil),
         {:ok, start} <- resume(checkpoint, row, state, scenario, first) do
      times =
        Stream.map(first..(first + count - 1), fn i ->
          Scenario.sample_offset(i, row.last_index, scenario.duration_s, scenario.output_step_s)
        end)

      case Samples.collect_times(times, start, row.rhs, elem(row.integrator, 0)) do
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

  defp resume(nil, row, _, scenario, 0), do: {:ok, Samples.initial(scenario, row.integrator)}

  defp resume(
         %{binding: binding, origin: state, cursor: %{index: i} = cursor, digest: digest},
         %{binding: binding},
         state,
         _,
         first
       )
       when i + 1 == first do
    if checkpoint_digest(binding, state, cursor) == digest,
      do: {:ok, cursor},
      else: {:error, :checkpoint_mismatch}
  end

  defp resume(_, _, _, _, _), do: {:error, :checkpoint_mismatch}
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
          epoch: %Epoch{scale: scale, seconds_since_j2000: t},
          position_km: r,
          velocity_km_s: v
        },
        %{frame: frame, time_scale: scale}
      )
      when is_number(t) do
    if Vector3.valid?(r) and Vector3.valid?(v), do: :ok, else: {:error, :invalid_state}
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
    if Keyword.keyword?(opts) and Keyword.keys(opts) -- [:outputs, :checkpoints] == [] do
      case Keyword.get(opts, :outputs, [:state]) do
        [:state] ->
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
