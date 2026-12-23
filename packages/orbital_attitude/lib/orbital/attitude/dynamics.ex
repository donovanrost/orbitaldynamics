defmodule Orbital.Attitude.Dynamics do
  @moduledoc """
  Integrate a rigid spacecraft on a supplied orbit. Initial and output attitudes
  use active body-to-inertial quaternions and spatial rates in degrees/s.
  See the package guide for the environment and discrete controller conventions.
  """
  alias Orbital.Attitude.{Native, Profile}
  alias Orbital.Attitude.Dynamics.{Inputs, Model, Result}
  alias Orbital.Foundation.{Arguments, Epoch, Frame, Quaternion, Vector3}

  @defaults [
    step_s: 1,
    tick_s: 1,
    tape_step_s: 30,
    diagnostics: true,
    settle_s: 0,
    max_steps: 2_000_000,
    max_step_s: 30,
    min_step_s: 1.0e-9,
    rtol: 1.0e-10,
    atol_q: 1.0e-12,
    atol_rate: 1.0e-13,
    atol_impulse: 1.0e-12
  ]
  @doc "Run a passive, open-loop or tracking arc. Returns {:ok, result} or the provider or integration failure."
  def propagate(%Model{} = m, initial, opts) do
    opts = Keyword.validate!(opts, [:duration_s, :orbit, :tracking, :wheel_command | @defaults])
    s = settings(m, initial, opts)
    q = Quaternion.new!(initial.quaternion)

    w =
      initial.angular_velocity_deg_s
      |> Arguments.vector!("initial rate")
      |> Vector3.scale(:math.pi() / 180)

    state = Tuple.to_list(q) ++ Tuple.to_list(Quaternion.rotate(Quaternion.inverse(q), w))
    h = Map.get(initial, :wheel_momentum_nms, List.duplicate(0.0, length(m.wheels)))
    if length(h) != length(m.wheels), do: raise(ArgumentError, "one momentum per wheel required")

    h =
      Enum.zip_with(h, m.wheels, fn x, wheel ->
        Arguments.number!(x, "wheel momentum", -wheel.cap, wheel.cap)
      end)

    with :ok <-
           Orbital.Astro.Environment.EphemerisTime.continuous_span(
             initial.epoch.scale,
             s.epoch,
             s.epoch + s.duration_s
           ),
         {tape_us, {:ok, tape}} <- :timer.tc(fn -> Inputs.tape(m, initial, s, opts[:orbit]) end),
         {guidance_us, {:ok, guidance}} <-
           :timer.tc(fn -> Inputs.guidance(opts[:tracking], initial, s) end),
         {kernel_us, {:ok, data}} <-
           :timer.tc(fn -> Native.integrate(m, s, state, h, tape, guidance) end) do
      {assembly_us, result} = :timer.tc(fn -> result(m, initial, s, data) end)

      {:ok,
       %{
         result
         | timings_us: %{
             tape: tape_us,
             guidance: guidance_us,
             kernel: kernel_us,
             assembly: assembly_us
           }
       }}
    else
      {:error, _} = error -> error
      {_, error} -> error
    end
  end

  @doc "Ordered stream of {model, initial, options} runs with diagnostics off by default."
  def propagate_many(jobs, concurrency \\ System.schedulers_online()) do
    Task.async_stream(
      jobs,
      fn {m, i, o} -> propagate(m, i, Keyword.put_new(o, :diagnostics, false)) end,
      max_concurrency: concurrency,
      timeout: :infinity
    )
    |> Stream.map(fn
      {:ok, result} -> result
      {:exit, reason} -> {:error, reason}
    end)
  end

  defp settings(m, i, opts) do
    if i.frame not in [Frame.earth_inertial_j2000(), Frame.gcrf()],
      do: raise(ArgumentError, "Earth inertial frame required")

    t = Epoch.to_seconds(i.epoch)
    duration = Arguments.positive!(Keyword.fetch!(opts, :duration_s), "duration")
    s = Map.new(@defaults, fn {k, _} -> {k, opts[k]} end)

    for k <- Map.keys(s) -- [:diagnostics, :settle_s, :max_steps],
        do: Arguments.positive!(s[k], Atom.to_string(k))

    unless is_boolean(s.diagnostics) and is_integer(s.max_steps) and s.max_steps in 1..10_000_000 and
             s.min_step_s <= s.max_step_s,
           do: raise(ArgumentError, "invalid integration limits")

    Arguments.number!(s.settle_s, "settle", 0, duration)
    n = length(m.wheels)
    track = opts[:tracking]
    open = opts[:wheel_command]
    if track && open, do: raise(ArgumentError, "select only one control mode")

    {wn, zeta} =
      if track do
        if n < 3, do: raise(ArgumentError, "tracking requires three independent wheel axes")
        params = Keyword.validate!(track, [:profile, :sources, omega_n: 0.2, zeta: 1.0])
        wn = Arguments.positive!(params[:omega_n], "natural frequency")
        z = Arguments.positive!(params[:zeta], "damping ratio")

        if wn * s.tick_s >= min(4 * z, 1 / z),
          do: raise(ArgumentError, "unstable linearized ZOH gains")

        {wn, z}
      else
        {0.0, 0.0}
      end

    command = open || List.duplicate(0.0, n)

    if length(command) != n or (open != nil and n == 0),
      do: raise(ArgumentError, "one command per wheel required")

    command = Enum.map(command, &Arguments.number!(&1, "command", -1.0e15, 1.0e15))

    {ticks, stride, outputs} =
      if track || open do
        stride = round(s.step_s / s.tick_s)

        if stride < 1 or abs(stride * s.tick_s - s.step_s) > 1.0e-12 * s.step_s,
          do: raise(ArgumentError, "output cadence must be a multiple of tick_s")

        ticks = Inputs.intervals(duration, s.tick_s)
        {ticks, stride, div(ticks - 1, stride) + 2}
      else
        {0, 1, Inputs.intervals(duration, s.step_s) + 1}
      end

    if t + duration <= t or t + min(s.step_s, s.tick_s) <= t,
      do: raise(ArgumentError, "epoch precision exhausted")

    Map.merge(s, %{
      epoch: t,
      duration_s: duration,
      ticks: ticks,
      stride: stride,
      outputs: outputs,
      wn: wn,
      zeta: zeta,
      command: command
    })
  end

  defp result(m, i, s, {rows, history, h, summary}) do
    <<stop::float-native, a::float-native, b::float-native, c::float-native, d::float-native,
      x::float-native, y::float-native, z::float-native>> =
      binary_part(rows, byte_size(rows) - 64, 64)

    segment = %{kind: :sampled, start: s.epoch, stop: stop, spans: rows}
    profile = Profile.new!(i.frame, i.epoch.scale, [segment])

    final = %{
      epoch: Epoch.new!(stop, i.epoch.scale),
      frame: i.frame,
      quaternion: {a, b, c, d},
      angular_velocity_deg_s: {x, y, z},
      wheel_momentum_nms: h
    }

    %Result{
      profile: profile,
      final_state: final,
      history: history,
      summary: summary,
      rotors: Enum.map(m.wheels, & &1.rotor),
      count: s.outputs,
      timings_us: %{}
    }
  end
end
