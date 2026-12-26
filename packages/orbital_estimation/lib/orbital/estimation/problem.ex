defmodule Orbital.Estimation.Problem do
  @moduledoc false
  alias Orbital.Astro.ForceModels.Force
  alias Orbital.Estimation.{Measurement, Station}
  alias Orbital.Astro.StationMotion
  alias Orbital.Foundation.Matrix
  alias Orbital.Foundation.{Arguments, Epoch}
  alias Orbital.Astro.Propagators.Numerical.DOP853

  @common [
    profile: false,
    integrator: {DOP853, []},
    force_parameters: [],
    frame_policy: :frame_bias,
    station_motion: nil,
    time_options: [],
    output_epochs: [],
    editing: true,
    thresholds: %{1 => 9.0, 2 => 11.83, 3 => 14.16, 6 => 20.06}
  ]
  @batch [
    prior: nil,
    warmup: 1,
    tolerance: 1.0e-3,
    max_iterations: 10,
    divergence_limit: 2
  ]
  def prepare(s, forces, measurements, opts) do
    with {:ok, o} <- options(opts, @common ++ @batch),
         true <-
           Enum.all?(
             [o.max_iterations, o.warmup, o.divergence_limit],
             &(is_integer(&1) and &1 >= 1)
           ) and
             Arguments.finite_number?(o.tolerance) and o.tolerance > 0 do
      prepare_observations(s, forces, measurements, o)
    else
      false -> {:error, :invalid_estimation_problem}
      error -> error
    end
  end

  def configuration(p, descriptions) do
    forces =
      Enum.with_index(p.forces, fn {module, _}, i ->
        case Enum.at(descriptions, i) do
          nil -> %{model: module, identity: :unidentified}
          desc -> %{model: module, settings: desc}
        end
      end)

    units =
      Enum.reduce(p.obs, Map.new(p.force_parameters, &{&1, "1"}), fn o, acc ->
        Map.merge(acc, o.measurement.parameter_units)
      end)

    prior = if p.prior, do: Map.take(p.prior, [:mean, :lower])

    p
    |> Map.take(Keyword.keys(@common ++ @batch))
    |> Map.drop([:profile, :prior])
    |> Map.merge(Map.get(p, :options, %{}) |> Map.drop([:profile]))
    |> Map.merge(%{
      prior: prior,
      forces: forces,
      frame_policy: policy_identity(p.frame_policy),
      central_body: p.scenario.central_body,
      parameter_units: units,
      initial_state: p.scenario.initial_state,
      spacecraft: p.scenario.spacecraft,
      measurement_models: Enum.frequencies_by(p.obs, & &1.model)
    })
    |> describe_tracking(p.obs)
    |> describe_motion(p.obs)
  end

  defp describe_tracking(config, obs) do
    models =
      for %{model: Station, measurement: %{data: {o, _, _}}} <- obs, uniq: true do
        profile =
          case o.uplink_hz do
            %Station.Frequency{digest: hash} -> %{sha256: hash}
            hz -> hz
          end

        ionosphere =
          for {leg, spec} <- o.ionosphere || %{}, into: %{} do
            case spec do
              {:stec, _} -> {leg, :stec}
              {:vtec, _, mapping} -> {leg, {:vtec, mapping}}
            end
          end

        %{
          path: o.path,
          tag: o.tag,
          kind: o.kind,
          scaling: o.scaling,
          turnaround: o.turnaround,
          carrier_hz: o.carrier_hz,
          uplink_hz: profile,
          ionosphere: ionosphere,
          atmosphere: if(o.atmosphere, do: :niell),
          transmit_atmosphere: if(o.transmit_atmosphere, do: :niell)
        }
      end

    if models == [], do: config, else: Map.put(config, :tracking_models, models)
  end

  defp describe_motion(%{station_motion: nil} = config, _),
    do: Map.delete(config, :station_motion)

  defp describe_motion(config, obs) do
    sites =
      for %{model: Station, measurement: %{data: {o, _, _}}} <- obs,
          %StationMotion.Site{} = site <- [o.site, o.transmitter],
          uniq: true,
          do: site

    %{config | station_motion: StationMotion.describe(config.station_motion, sites)}
  end

  defp policy_identity(%Orbital.Astro.EarthOrientation.Timeline{source: :nominal}),
    do: %{kind: :nominal_zero}

  defp policy_identity(%Orbital.Astro.EarthOrientation.Timeline{} = timeline),
    do: %{kind: :iers, source: Orbital.Astro.EarthOrientation.Timeline.describe(timeline)}

  defp policy_identity(policy) when is_atom(policy), do: policy
  defp policy_identity(_), do: %{identity: :unidentified}

  def shared_keys, do: Keyword.keys(@common)

  def prepare_filter(s, forces, measurements, opts) do
    with {:ok, o} <- options(opts, @common), do: prepare_observations(s, forces, measurements, o)
  end

  defp options(opts, defaults) do
    if Keyword.keyword?(opts) and Keyword.keys(opts) -- Keyword.keys(defaults) == [],
      do: {:ok, Map.new(Keyword.merge(defaults, opts))},
      else: {:error, :invalid_estimation_problem}
  end

  defp prepare_observations(s, forces, measurements, o) do
    with true <- valid_options?(o),
         :ok <-
           if(is_nil(o.station_motion), do: :ok, else: StationMotion.validate(o.station_motion)),
         {:ok, obs} <-
           observations(measurements, %{
             state: s.initial_state,
             central_body: s.central_body,
             frame_policy: o.frame_policy,
             station_motion: o.station_motion,
             time_options: o.time_options
           }),
         {:ok, nominal} <- merge_parameters(obs),
         {:ok, force_vals} <- force_values(s, forces, o.force_parameters),
         mids = Map.keys(nominal) |> Enum.sort(),
         ids = o.force_parameters ++ mids,
         true <- Enum.uniq(ids) == ids,
         x = state_vector(s.initial_state) ++ force_vals ++ Enum.map(mids, &nominal[&1]),
         {:ok, prior, scales} <- prior(Map.get(o, :prior), x),
         obs_epochs = Enum.flat_map(obs, fn %{measurement: m} -> m.epochs end),
         all = obs_epochs ++ o.output_epochs,
         true <-
           Enum.all?(
             all,
             &match?(%Epoch{scale: scale} when scale == s.initial_state.epoch.scale, &1)
           ),
         ts = Enum.map(all, &Epoch.diff(&1, s.initial_state.epoch)),
         :ok <- coverage(ts, s.duration_s),
         epochs = Map.new(Enum.zip(all, ts)),
         # Distinct requested instants must remain distinct on the solver's elapsed-time grid.
         by_offset = Map.new(epochs, fn {epoch, t} -> {t, epoch} end),
         true <- map_size(by_offset) == map_size(epochs),
         true <-
           not o.editing or
             Enum.all?(obs, fn %{measurement: m} ->
               not m.enabled or Map.has_key?(o.thresholds, length(m.observed))
             end) do
      {:ok,
       Map.merge(o, %{
         scenario: s,
         forces: forces,
         obs: obs,
         epochs: epochs,
         by_offset: Map.put(by_offset, 0.0, s.initial_state.epoch),
         offsets: Enum.uniq(Enum.sort(ts)),
         ids: ids,
         mids: mids,
         x: x,
         prior: prior,
         scales: scales
       })}
    else
      false -> {:error, :invalid_estimation_problem}
      error -> error
    end
  end

  defp valid_options?(o) do
    is_boolean(o.profile) and is_boolean(o.editing) and is_list(o.force_parameters) and
      is_list(o.output_epochs) and
      Keyword.keyword?(o.time_options) and
      is_map(o.thresholds) and
      Enum.all?(o.thresholds, fn {k, v} ->
        is_integer(k) and k > 0 and Arguments.finite_number?(v) and v > 0
      end)
  end

  defp coverage(ts, duration) do
    cond do
      Enum.any?(ts, &(&1 < 0)) -> {:error, :epoch_after_measurement}
      Enum.any?(ts, &(&1 > duration)) -> {:error, :outside_arc}
      true -> :ok
    end
  end

  defp model(%mod{} = input), do: {mod, input}
  defp model({mod, arg}) when is_atom(mod), do: {mod, arg}
  defp model(_), do: {nil, nil}

  defp prepare_group({mod, rows}, ctx) do
    args = Enum.map(rows, fn {{_, arg}, _} -> arg end)

    results =
      cond do
        not Code.ensure_loaded?(mod) or not function_exported?(mod, :prepare, 2) -> []
        function_exported?(mod, :prepare_many, 2) -> mod.prepare_many(args, ctx)
        true -> Enum.map(args, &mod.prepare(&1, ctx))
      end

    if is_list(results) and length(results) == length(rows) do
      Enum.zip_with(rows, results, fn {_, i}, result -> {i, mod, result} end)
    else
      Enum.map(rows, fn {_, i} -> {i, mod, {:error, :invalid_model}} end)
    end
  end

  defp observations(measurements, ctx) do
    measurements
    |> Enum.map(&model/1)
    |> Enum.with_index()
    |> Enum.group_by(fn {{mod, _}, _} -> mod end)
    |> Enum.flat_map(&prepare_group(&1, ctx))
    |> List.keysort(0)
    |> Enum.reduce_while({:ok, []}, fn {i, mod, result}, {:ok, acc} ->
      with {:ok, %Measurement{} = m} <- result,
           true <- is_list(m.observed) and is_list(m.units),
           n = length(m.observed),
           true <-
             Measurement.valid_periods?(m.periods, n) and Matrix.vector?(m.observed, n) and
               length(m.units) == n and is_boolean(m.enabled) and
               is_list(m.epochs) and m.epochs != [] and is_map(m.parameters) and
               Enum.all?(Map.values(m.parameters), &Arguments.finite_number?/1),
           {:ok, l} <- Matrix.cholesky(m.covariance, n) do
        {:cont,
         {:ok,
          [
            %{index: i, model: mod, measurement: m, lower: l, whitening: Matrix.whitening(l)}
            | acc
          ]}}
      else
        {:error, r} -> {:halt, {:error, {:measurement, i, r}}}
        _ -> {:halt, {:error, {:measurement, i, :invalid_model}}}
      end
    end)
    |> case do
      {:ok, obs} -> {:ok, Enum.reverse(obs)}
      e -> e
    end
  end

  defp merge_parameters(obs) do
    Enum.reduce_while(obs, {:ok, %{}}, fn %{measurement: m}, {:ok, acc} ->
      if Enum.any?(m.parameters, fn {k, v} -> Map.get(acc, k, v) != v end),
        do: {:halt, {:error, :inconsistent_parameter}},
        else: {:cont, {:ok, Map.merge(acc, m.parameters)}}
    end)
  end

  defp force_values(_, _, []), do: {:ok, []}

  defp force_values(s, forces, ids) do
    keys =
      for {:force, i, key} <- ids,
          is_atom(key) and is_integer(i) and i >= 0 and i < length(forces),
          do: key

    values = Enum.map(keys, &Map.get(s.spacecraft, &1))

    with true <-
           length(Enum.uniq(keys)) == length(ids) and
             Enum.all?(values, &Arguments.finite_number?/1),
         {:ok, prepared} <- Force.prepare_all(forces, s, :partials) do
      # Changing one spacecraft field changes every term which reads it. The
      # selected variational column describes just one force contribution.
      owners =
        Enum.map(prepared, fn {module, data} ->
          Map.get(module.describe(data), :estimable_parameters, [])
        end)

      if Enum.all?(ids, fn {:force, i, key} ->
           key in Enum.at(owners, i) and Enum.count(owners, &(key in &1)) == 1
         end), do: {:ok, values}, else: {:error, :invalid_force_parameters}
    else
      false -> {:error, :invalid_force_parameters}
      error -> error
    end
  end

  defp prior(nil, x),
    do: {:ok, nil, [1, 1, 1, 0.001, 0.001, 0.001] ++ List.duplicate(1, length(x) - 6)}

  defp prior(%{mean: mean, covariance: p}, x) do
    with true <- Matrix.vector?(mean, length(x)), {:ok, l} <- Matrix.cholesky(p, length(x)) do
      {:ok, %{mean: mean, lower: l, rows: Matrix.whiten(l, Matrix.identity(length(x)))},
       Enum.map(Matrix.diag(p), &:math.sqrt/1)}
    else
      _ -> {:error, :invalid_prior}
    end
  end

  defp prior(_, _), do: {:error, :invalid_prior}

  def state_vector(state),
    do: Tuple.to_list(state.position_km) ++ Tuple.to_list(state.velocity_km_s)

  def scenario(p, x) do
    {r, x} = Enum.split(x, 3)
    {v, values} = Enum.split(x, 3)

    state = %{
      p.scenario.initial_state
      | position_km: List.to_tuple(r),
        velocity_km_s: List.to_tuple(v)
    }

    craft =
      Enum.zip(p.force_parameters, values)
      |> Enum.reduce(p.scenario.spacecraft, fn {{:force, _, key}, value}, craft ->
        Map.replace!(craft, key, value)
      end)

    {%{p.scenario | initial_state: state, spacecraft: craft}, Map.new(Enum.zip(p.ids, values))}
  end
end
