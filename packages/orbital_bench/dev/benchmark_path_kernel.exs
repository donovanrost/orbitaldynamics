# From orbital_mission_reference, after running ../orbital_mission_analysis/native/platform/build:
# MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_path_kernel.exs
alias Orbital.Astro.{Propagators.J2, SphericalScene}
alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
alias Orbital.Foundation.{CentralBody, Epoch, Frame, Pointing, StateVector}
alias Orbital.MissionAnalysis.Path.Checks.Angular
alias Orbital.MissionAnalysis.Native
alias Orbital.Reflector.Path.Checks.ReflectedBeam

Native.load!("../orbital_mission_analysis/native/platform/target/release/liborbital_platform")
{:ok, data} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())
body = CentralBody.earth()
frame = Frame.earth_inertial_j2000()
scene = SphericalScene.new!(body, frame, :utc, {CachedEnvironment, data})
start = 820_500_000.0
s = StateVector.new!({7000.0, 0.0, 0.0}, {0.0, 7.4, -1.0}, Epoch.new!(start, :utc), frame)

anchor = fn i ->
  {:ok, state} = J2.coast(s, body, i * 0.25, 30)
  state
end

pack = fn states ->
  for st <- states,
      v <- [
        st.epoch.seconds_since_j2000
        | Tuple.to_list(st.position_km) ++ Tuple.to_list(st.velocity_km_s)
      ],
      into: <<>>,
      do: <<v::float-native>>
end

point = Pointing.new!(frame, {1, 0, 0, 0})
limb = %{kind: "body_limb", scene: scene, axis: {0.0, 1.0, 0.0}, low: -180.0, high: 180.0}
mode = %{"parameters" => %{"optical_behavior" => "blocked_by_assumption"}}
params = Native.parameters(body, limb.axis, limb.low, limb.high)
states = Enum.map(0..511, anchor)
exact = pack.(states)
sparse = pack.(Enum.take_every(states, 120))

# With an anchor at every tick there is no propagation work in either measurement.
scalar = fn ->
  for state <- states, reduce: :ok do
    :ok ->
      {:ok, _} = Angular.evaluate(state, point, mode, limb)
      {:ok, _} = ReflectedBeam.evaluate(state, point, mode, %{})
      :ok
  end
end

native = fn ->
  {512, _} = Native.check(exact, params, start, 0.25, 512, 1, {0, 0})
  :ok
end

rate = fn fun ->
  :ok = fun.()
  {us, :ok} = :timer.tc(fn -> Enum.each(1..1000, fn _ -> :ok = fun.() end) end)
  1.024e12 / us
end

scalar_rate = rate.(scalar)
native_rate = rate.(native)

# Include RK4 in the time-slice check, using the maximum production chunk.
latency = fn skip ->
  times =
    for _ <- 1..10000 do
      before = System.monotonic_time(:nanosecond)
      {512, _} = Native.check(sparse, params, start, 0.25, 512, 1, skip)
      (System.monotonic_time(:nanosecond) - before) / 1000
    end
    |> Enum.sort()

  %{p50: Enum.at(times, 4999), p99: Enum.at(times, 9899), max: List.last(times)}
end

IO.puts(
  :json.encode(%{
    scalar_decisions_s: scalar_rate,
    native_decisions_s: native_rate,
    speedup: native_rate / scalar_rate,
    call_us: latency.({0, 0}),
    stride_four_us: latency.({3, 4})
  })
)
