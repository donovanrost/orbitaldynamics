defmodule Orbital.Events.Access.Native do
  @moduledoc false
  @on_load :load
  def load, do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_events), ~c"access"), 0)
  def ground(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def sampled(_, _, _, _), do: :erlang.nif_error(:not_loaded)
end

defmodule Orbital.Events.Access do
  @moduledoc false
  alias Orbital.Astro.{AccessGeometry, EarthOrientation.Timeline}
  alias Orbital.Events.Access.Native
  alias Orbital.Foundation.Frame

  @eme Frame.earth_inertial_j2000()
  @gcrf Frame.gcrf()
  @scales %{utc: 0, tai: 1, tt: 2, tdb: 3}

  def prepare([a, _ | _] = states, source) do
    scale = a.epoch.scale
    frame = a.frame

    orientation =
      case source do
        %AccessGeometry.Samples{orientation: orientation} -> orientation
        other -> other
      end

    model =
      case orientation do
        :synthetic ->
          {true, 0, false, nil, AccessGeometry.synthetic_rate_rad_s()}

        # A fixed packed header only carries UT1−UTC. Preserve an explicit
        # continuous UT1−TAI offset, including across leap transitions.
        %Timeline{source: %Orbital.Astro.EarthOrientation.Parameters{ut1_tai: offset}}
        when not is_nil(offset) ->
          nil

        %Timeline{packed: packed, predicted: policy}
        when is_tuple(packed) and frame in [@eme, @gcrf] and is_map_key(@scales, scale) ->
          {frame == @eme, Map.fetch!(@scales, scale), policy == :reject, packed, nil}

        _ ->
          nil
      end

    if model &&
         Enum.all?(
           states,
           &(&1.frame == frame and &1.epoch.scale == scale and
               abs(&1.epoch.seconds) <= 4_503_599_627_370_496)
         ) do
      data =
        for %{epoch: e, position_km: {x, y, z}, velocity_km_s: {u, v, w}} <- states, into: <<>> do
          <<e.seconds::signed-native-64, e.femtoseconds::signed-native-64, x::float-native,
            y::float-native, z::float-native, u::float-native, v::float-native, w::float-native>>
        end

      {data, model}
    end
  end

  def prepare(_, _), do: nil

  def location({up, origin}, site), do: {up, origin, site.minimum_elevation_deg * 1.0}

  def value_tolerance_deg, do: 1.0e-9

  def ground({data, model}, sites, opts) do
    step = opts[:max_check_step_s]
    tol = opts[:time_tolerance_s]
    limit = opts[:max_iterations]

    if is_number(tol) and tol > 0 and is_integer(limit) and limit in 1..128 do
      Native.ground(
        data,
        model,
        sites,
        {step * 1.0, tol * 1.0, limit, opts[:max_evaluations], value_tolerance_deg()}
      )
    end
  end

  def ground(nil, _, _), do: nil

  # Dense sources and unsupported models use the original evaluator. On a
  # failed solve it also reconstructs the detector-specific error at the edge.
  def samples(tr, object, site, timeline, controls) do
    input = if is_nil(tr.assumptions[:dense_ephemeris]), do: prepare(tr.states, timeline)

    result =
      with {data, model} <- input do
        Native.sampled(data, model, location(site, object), mode(controls))
      end

    case result do
      nil ->
        with {:ok, elevations} <-
               Orbital.Events.SampledBoundary.map(
                 tr.states,
                 &AccessGeometry.elevation(&1, site, timeline)
               ) do
          samples = records(tr.states, elevations, object)

          groups =
            samples
            |> Enum.chunk_by(& &1.visible)
            |> Enum.filter(fn [first | _] -> first.visible end)

          {:ok, samples, groups, controls}
        end

      {elevations, runs} ->
        states = List.to_tuple(tr.states)

        roots =
          for {i, j, rise, set} <- runs,
              {k, root} <- [{i - 1, rise}, {j, set}],
              root != nil,
              into: %{},
              do: {elem(states, k).epoch, root}

        linear = controls == :linear or match?(%{mode: :linear_sample_crossing}, controls)
        samples = records(tr.states, elevations, object, if(linear, do: roots))
        tuple = List.to_tuple(samples)
        groups = for {i, j, _, _} <- runs, do: for(k <- i..j, do: elem(tuple, k))

        controls = if is_map(controls), do: Map.put(controls, :roots, roots), else: controls
        {:ok, samples, groups, controls}
    end
  end

  defp records(states, elevations, site, fractions \\ nil) do
    Enum.zip_with(states, elevations, fn state, e ->
      sample = %{
        state: state,
        visible: e >= site.minimum_elevation_deg,
        elevation_deg: e,
        elevation_margin_deg: e - site.minimum_elevation_deg
      }

      case fractions && fractions[state.epoch] do
        nil -> sample
        root -> Map.put(sample, :linear_fraction, elem(root, 1))
      end
    end)
    |> Enum.with_index(&Map.put(&1, :index, &2))
  end

  defp mode(%{mode: mode, root_tolerance_s: t, root_max_iterations: n}),
    do: {if(mode == :bracketed_root, do: 1, else: 2), t * 1.0, n}

  defp mode(_), do: {0, 1.0, 1}
end
