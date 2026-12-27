defmodule Orbital.Attitude.Baseline.Corpus do
  @moduledoc false
  alias Orbital.Attitude.{Dynamics, Profile}
  alias Orbital.Attitude.Baseline.Scenarios
  alias Orbital.Attitude.Dynamics.{Inputs, Model, Result}
  alias Orbital.Foundation.{Epoch, Frame}

  @frame Frame.earth_inertial_j2000()
  @rest %{
    frame: @frame,
    epoch: Epoch.new!(0, :utc),
    quaternion: {1, 0, 0, 0},
    angular_velocity_deg_s: {0, 0, 0}
  }
  @axes [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}]
  @wheels for a <- @axes, do: [axis: a, max_torque_nm: 0.04, capacity_nms: 0.2]
  @curve [rotor_kg_m2: 0.001, torque_speed: [{0, 0.04}, {100, 0.04}, {200, 0.02}]]
  @dir Path.expand("../fixtures/dynamics_baseline", __DIR__)

  defp model(opts \\ []),
    do: Model.new!([inertia_tensor_kg_m2: [[2, 0, 0], [0, 3, 0], [0, 0, 4]]] ++ opts)

  defp spin(w), do: %{@rest | angular_velocity_deg_s: w}

  defp open(h, u, duration, curve \\ []) do
    {model(wheels: [hd(@wheels) ++ curve]), Map.put(@rest, :wheel_momentum_nms, [h]),
     [duration_s: duration, wheel_command: [u]]}
  end

  defp hold(q, wn \\ 0.2, sign \\ 1) do
    p = Profile.new!(@frame, :utc, [Profile.hold(0, 2.25, q)])

    {model(wheels: @wheels), %{@rest | quaternion: {sign, 0, 0, 0}},
     [duration_s: 2.25, settle_s: 1, tracking: [profile: p, omega_n: wn, zeta: 1.0]]}
  end

  def cases do
    half = {0, 0, 0, 1}
    s = :math.sin(5.0e-7)
    c = :math.cos(5.0e-7)
    basic = model()
    {bus, pose, tracking} = Scenarios.nadir(0, 1, 3, true)
    # Start off nadir so gravity-gradient torque is resolved above the comparison floor.
    tilted = %{
      pose
      | quaternion:
          Orbital.Foundation.Quaternion.multiply(
            pose.quaternion,
            Orbital.Foundation.Quaternion.increment({1, 2, 0})
          )
    }

    short = [
      free: {basic, spin({1, 2, -3}), [duration_s: 3]},
      gyrostat:
        {model(wheels: [hd(@wheels)]), Map.put(spin({0, 1, 0}), :wheel_momentum_nms, [0.1]),
         [duration_s: 3]},
      bias: {model(bias_nm: {0.01, 0, 0}), @rest, [duration_s: 2.25]},
      rated: open(0, 0.05, 1),
      below_rating: open(0, 0.039, 1),
      envelope: open(0.14, 0.03, 1, @curve),
      below_envelope: open(0.14, 0.02, 1, @curve),
      reversal: open(-0.045, 0.04, 2.25, @curve),
      capacity: open(0.145, 0.03, 2.25),
      tiny: open(0.16999999, 0.03, 1.000001),
      tie: hold(half),
      negative_reference: hold({0, 0, 0, -1}),
      negative_initial: hold(half, 0.2, -1),
      before_pi: hold({s, 0, 0, c}),
      after_pi: hold({-s, 0, 0, c}),
      regulation: hold({1, 0, 0, 0.02}),
      stable: hold({1, 0, 0, 0.02}, 0.99999),
      nadir: {bus, tilted, tracking}
    ]

    acquisitions = for i <- 0..15, do: {"acquisition_#{i}", Scenarios.acquisition(i)}
    short ++ acquisitions ++ errors(basic)
  end

  defp errors(m) do
    fast = spin({240, 0, 0})
    {environment, initial, _} = Scenarios.nadir(0, 1, 1, true)

    providers =
      for reason <- [
            :missing_orbit,
            :incomplete_orbit,
            :orbit_frame_or_epoch,
            :invalid_orbit_row,
            :invalid_orbit,
            :invalid_solar_geometry,
            :provider_error,
            :provider_unknown
          ] do
        opts =
          if reason == :missing_orbit,
            do: [],
            else: [orbit: fn times -> provider(reason, times) end]

        {reason, {environment, initial, [duration_s: 1] ++ opts}}
      end

    wheel64 = @wheels |> Stream.cycle() |> Enum.take(64)

    providers ++
      [
        unstable: hold({1, 0, 0, 0}, 1.0),
        above_bound: hold({1, 0, 0, 0}, 1.00001),
        bad_length: {m, @rest, [duration_s: 1, wheel_command: [1]]},
        bad_momentum: open(0.3, 0, 1),
        ambiguous: {m, fast, [duration_s: 1]},
        step_limit: {m, fast, [duration_s: 1, max_steps: 1]},
        step_underflow: {m, fast, [duration_s: 1, min_step_s: 1, max_step_s: 1]},
        history_limit: {model(wheels: wheel64), @rest, [duration_s: 300_000]},
        leap: {m, %{@rest | epoch: Epoch.new!(536_500_799, :utc)}, [duration_s: 2]}
      ]
  end

  defp provider(:provider_error, _), do: {:error, :offline}
  defp provider(:provider_unknown, _), do: {:unknown, :coverage}
  defp provider(:incomplete_orbit, _), do: {:ok, []}

  defp provider(reason, times) do
    {:ok, rows} = Scenarios.circular(times, 0, 1)

    {:ok,
     for row <- rows do
       case reason do
         :invalid_orbit_row -> %{}
         :orbit_frame_or_epoch -> put_in(row.state.epoch, Epoch.new!(42, :utc))
         :invalid_orbit -> put_in(row.state.position_km, {1.0, 0.0, 0.0})
         :invalid_solar_geometry -> %{row | sun_position_km: row.state.position_km}
       end
     end}
  end

  def path(name), do: Path.join(@dir, "#{name}.json")

  def record({name, {m, i, opts}}) do
    input = %{model: m, initial: i, options: opts}

    result =
      try do
        Dynamics.propagate(m, i, opts)
      rescue
        e in ArgumentError -> {:raise, e.__struct__, Exception.message(e)}
      end

    output =
      case result do
        {:ok, r} ->
          base = %{
            summary: r.summary,
            final_state: r.final_state,
            count: r.count,
            sha256: Scenarios.fingerprint(r)
          }

          if r.history == <<>>, do: base, else: Map.merge(base, trace(r, i, opts))

        error ->
          %{error: error}
      end

    source = if name == :nadir, do: :circular_7000km, else: name
    json(%{input: input, output: output}, source)
  end

  defp trace(r, i, opts) do
    grid = %{epoch: 0.0, ticks: r.count - 1, tick_s: 1.0, duration_s: opts[:duration_s]}
    {:ok, bytes} = Inputs.guidance(opts[:tracking], i, grid)

    guidance =
      for <<a::float-native, b::float-native, c::float-native, d::float-native, x::float-native,
            y::float-native, z::float-native, u::float-native, v::float-native,
            w::float-native <- bytes>>,
          do: %{quaternion: {a, b, c, d}, spatial_rad_s: {x, y, z}, spatial_rad_s2: {u, v, w}}

    spans = hd(r.profile.segments).spans

    rows =
      for {<<t::float-native, a::float-native, b::float-native, c::float-native, d::float-native,
             x::float-native, y::float-native, z::float-native>>, k} <-
            Enum.with_index(for <<row::binary-size(64) <- spans>>, do: row) do
        %{epoch_s: ^t} = node = Result.at(r, k)
        Map.merge(node, %{quaternion: {a, b, c, d}, angular_velocity_deg_s: {x, y, z}})
      end

    %{guidance: guidance, rows: rows}
  end

  defp json(nil, _), do: :null
  defp json(x, s) when is_function(x), do: to_string(s)
  defp json(%_{} = x, s), do: json(Map.from_struct(x), s)
  defp json(x, s) when is_map(x), do: Map.new(x, fn {k, v} -> {to_string(k), json(v, s)} end)
  defp json(x, s) when is_tuple(x), do: json(Tuple.to_list(x), s)

  defp json([_ | _] = x, s) do
    if Keyword.keyword?(x), do: json(Map.new(x), s), else: Enum.map(x, &json(&1, s))
  end

  defp json(x, _) when is_atom(x) and x not in [nil, true, false], do: Atom.to_string(x)
  defp json(x, _), do: x

  def write do
    for {name, _} = entry <- cases() do
      data = record(entry)
      File.write!(path(name), :json.format(data))
    end
  end
end
