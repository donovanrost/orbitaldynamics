# Run from orbital_astro with mix run dev/capture_body_stages.exs OUTPUT_DIR
# The observer records the scalar integrator's actual calls, including dense stages.
defmodule CaptureBodyStages do
  alias Orbital.Astro.{Scenario, Propagators.Numerical}
  alias Orbital.Astro.Environment.{AnalyticMoon, AnalyticSun, Ephemeris, StagePositions}
  alias Orbital.Astro.ForceModels.ThirdBody
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector}

  alias Orbital.Astro.ForceModels.Force

  # Exercise Force.compile's shared setup without changing the physics.
  # The witness requests the same Sun as ThirdBody and checks the slot.
  defmodule SolarWitness do
    def position_handles({_, sun}), do: [{:tdb, sun}]
    def bind_positions({mu, sun}, [slot]), do: {mu, sun, slot}

    def acceleration({mu, sun, slot}, t, r, v, stage) do
      expected = Ephemeris.position(sun, t)
      ^expected = StagePositions.position(slot, :prepared, stage)
      Numerical.Gravity.acceleration(mu, t, r, v, nil)
    end
  end

  defdelegate describe(p), to: ThirdBody
  defdelegate prepare(config, ctx), to: ThirdBody

  def acceleration(p, t, r, v, nil) do
    a = ThirdBody.acceleration(p, t, r, v, nil)
    {bound, setup} = Process.get(:shared)
    {:ok, stage} = setup.(t)
    ^a = ThirdBody.acceleration(bound, t, r, v, stage)
    direct = Process.get(:direct).(t, r, v)
    shared = Process.get(:combined).(t, r, v)
    Process.put(:rows, [{t, r, v, a, direct, shared} | Process.get(:rows)])
    a
  end

  defp bits(xs), do: for(x <- xs, into: "", do: Base.encode16(<<x::float>>) <> " ")

  defp source({h, gm, _}) do
    [{_, _, true, true, chain}] = h.pieces
    header = "body #{h.target} #{h.identity} " <> bits([gm, h.lo, h.hi]) <> "\n"

    [
      header
      | Enum.map(chain, fn {init, step, first, records} ->
          [{mid, radius, p, <<>>}] = Tuple.to_list(records)

          [
            "grid ",
            Integer.to_string(first),
            " ",
            bits([init, step, mid, radius]),
            bits(for <<a::little-float <- p>>, do: a),
            "\n"
          ]
        end)
    ]
  end

  def run(start, dir) do
    epoch = Epoch.new!(start, :tdb)
    span = {epoch, Epoch.add(epoch, 6000)}

    state =
      StateVector.new!({7000.0, 0.0, 0.0}, {0.0, 7.55, 0.0}, epoch, Frame.earth_inertial_j2000())

    scenario =
      Scenario.new!(:arc, Spacecraft.new!(:sat, 250.0), state,
        duration_s: 6000.0,
        output_step_s: 60.0
      )

    {:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")

    bodies =
      for {target, gm} <- Orbital.Astro.Trajectory.Numerical.third_body_gm() do
        mod = if target == :sun, do: AnalyticSun, else: AnalyticMoon

        {:ok, h} =
          if start == 0,
            do: mod.prepare(span, outputs: :position),
            else: Ephemeris.prepare(k, target, :earth, span, axes: :eci_j2000, outputs: :position)

        {h, gm, "gm_de440.tpc"}
      end

    {:ok, p} = ThirdBody.prepare(bodies, scenario)

    {[{_, bound}, _], setup} =
      StagePositions.plan([{ThirdBody, p}, {ThirdBody, %{p | bodies: Enum.take(bodies, 1)}}])

    {:ok, mu} = Numerical.Gravity.prepare([], scenario)
    [{sun, _, _} | _] = bodies
    Code.ensure_loaded!(SolarWitness)
    Process.put(:direct, Force.compile([{Numerical.Gravity, mu}, {ThirdBody, p}]))
    Process.put(:combined, Force.compile([{SolarWitness, {mu, sun}}, {ThirdBody, p}]))
    Process.put(:shared, {bound, setup})
    Process.put(:rows, [])

    {:ok, _} =
      Numerical.propagate(
        scenario,
        [{Numerical.Gravity, []}, {__MODULE__, bodies}],
        {Numerical.DOP853, [max_step_s: 60.0, retain_steps: 4096]}
      )

    rows = Enum.reverse(Process.get(:rows))
    IO.inspect({start, length(rows)})

    samples =
      if System.get_env("ALL_STAGES"),
        do: rows,
        else: Enum.take(rows, 3) ++ Enum.take_every(rows, 160) ++ Enum.take(rows, -2)

    stages =
      for {t, r, v, a, direct, shared} <- Enum.uniq(samples) do
        ["stage ", bits([t | Enum.flat_map([r, v, a, direct, shared], &Tuple.to_list/1)]), "\n"]
      end

    out = [Enum.map(bodies, &source/1), stages]

    File.write!(
      Path.join(dir, "#{start}.txt"),
      IO.iodata_to_binary(out) |> String.replace(" \n", "\n")
    )
  end
end

for start <- [0, 820_497_600], do: CaptureBodyStages.run(start, hd(System.argv()))
