# From orbital_astro after native/gravity_field/build, set COST_G to the
# local comparison directory and run mix run ../orbital_bench/dev/tidal_gravity.exs
alias Orbital.Astro.{
  Scenario,
  Environment.Ephemeris,
  ForceModels.GravityField,
  Propagators.Numerical
}

alias Orbital.Astro.EarthOrientation.{Series, Timeline}
alias Orbital.Foundation.{Epoch, Frame, StateVector, Spacecraft, Vector3}
alias GravityField.{Coefficients, TideTable, Native}

defmodule TideBench do
  def field(n) do
    terms =
      for i <- 0..n, j <- 0..i, into: %{} do
        c =
          case {i, j} do
            {0, 0} -> 1.0
            {2, 0} -> -4.84165e-4
            _ -> 0.0
          end

        {{i, j}, {c, 0.0}}
      end

    %Coefficients{
      terms: terms,
      description: %{
        degree: n,
        order: n,
        mu_km3_s2: 398_600.4415,
        radius_km: 6378.1363,
        tide_system: :tide_free
      }
    }
  end

  def time(p, mode, start, count) do
    samples =
      for _ <- 1..5 do
        {us, _} =
          :timer.tc(fn ->
            for i <- 1..count, reduce: nil do
              _ ->
                case mode do
                  :acceleration ->
                    {_, _, _} =
                      GravityField.acceleration(
                        p,
                        start + i * 5,
                        {6800.0, 1050.0, -720.0},
                        nil,
                        nil
                      )

                  :partials ->
                    {_, _, nil, []} =
                      GravityField.partials(
                        p,
                        start + i * 5,
                        {6800.0, 1050.0, -720.0},
                        nil,
                        nil,
                        []
                      )
                end
            end
          end)

        us / count
      end

    Enum.at(Enum.sort(samples), 2)
  end

  def unit(v), do: Vector3.scale(v, 1 / Vector3.norm(v))

  def difference(ref, last) do
    r = unit(ref.position_km)
    n = unit(Vector3.cross(r, ref.velocity_km_s))
    delta = Vector3.scale(Vector3.subtract(last.position_km, ref.position_km), 1000)
    [Vector3.norm(delta) | Enum.map([r, Vector3.cross(n, r), n], &Vector3.dot(delta, &1))]
  end

  def arc(s, opts) do
    {us, {:ok, trajectory}} =
      :timer.tc(fn ->
        Numerical.propagate(s, [{GravityField, opts}], {Numerical.RK4, [max_step_s: 20.0]})
      end)

    {us / 1000, List.last(trajectory.states)}
  end
end

:ok = Native.load("native/gravity_field/target/release/liborbital_gravity_field")

{:ok, series} =
  Series.parse(File.read!("test/fixtures/earth_orientation/b_end.txt"), subdaily: [])

start = (61345 - 51544.5) * 86400 + 37
epoch = Epoch.new!(start, :tai)
lo = Epoch.add(epoch, -1800)
hi = Epoch.add(epoch, 88200)
{:ok, tl} = Timeline.prepare(series, lo, hi)
{:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")

body = fn key, gm ->
  {:ok, h} = Ephemeris.prepare(k, key, :earth, {lo, hi}, axes: :eci_j2000, outputs: :position)
  {h, gm, "fixed verification GM"}
end

solid = [sun: body.(:sun, 1.32712440018e11), moon: body.(:moon, 4902.800066)]
inc = 97.4 * :math.pi() / 180
v = :math.sqrt(398_600.4415 / 6878.1363)

state =
  StateVector.new!(
    {6878.1363, 0.0, 0.0},
    {0.0, v * :math.cos(inc), v * :math.sin(inc)},
    epoch,
    Frame.earth_inertial_j2000()
  )

# Short orientation regression workload using the same source data and field.
short? = "--orientation" in System.argv()
duration = if short?, do: 1200.0, else: 86400.0

s =
  Scenario.new!(:leo, Spacecraft.new!(:sat, 100.0), state,
    duration_s: duration,
    output_step_s: duration
  )

dir = System.fetch_env!("COST_G")

love =
  for line <- File.stream!(Path.join(dir, "Load_Love2_CM.txt")),
      not String.starts_with?(line, "#"),
      [id, _, _, k] <- [String.split(line)],
      String.to_integer(id) > 6,
      into: %{},
      do: {String.to_integer(id), String.to_float(String.replace(k, "D", "E"))}

{:ok, desai} =
  TideTable.load(Path.join(dir, "desaiscopolecoef.txt"), :desai, degree: 30, load_love: love)

load = fn a ->
  {:ok, t} =
    TideTable.load(Path.join(dir, "oceanTide_FES2014b.potential.iers.txt"), :ocean,
      degree: 30,
      admittance: a
    )

  t
end

ocean = load.(:none)
minor = load.(:iers)

cases = [
  step1: [solid: [step2: false] ++ solid],
  solid: [solid: solid],
  pole: [solid_pole: true],
  degree2: [ocean_pole: :degree2],
  solid_poles: [solid: solid, solid_pole: true, ocean_pole: :degree2],
  desai: [ocean_pole: desai],
  major: [ocean: ocean],
  minor: [ocean: minor],
  all: [solid: solid, solid_pole: true, ocean_pole: desai, ocean: minor]
]

runs =
  if short?,
    do: [{:native, 70}],
    else: for(b <- [:native, :elixir], n <- [20, 70, 120], do: {b, n})

cases = if short?, do: Keyword.take(cases, [:solid, :pole, :all]), else: cases

for {backend, n} <- runs do
  {:ok, prepared} = GravityField.prepare_field(TideBench.field(n), backend: backend)
  base = [field: prepared, body_frame: {:iers, tl}]
  {:ok, p} = GravityField.prepare(base, s)
  {ms, ref} = TideBench.arc(s, base)

  count =
    cond do
      short? -> 300
      backend == :native -> 1800
      true -> 180
    end

  IO.inspect(
    {backend, n, :static, TideBench.time(p, :acceleration, start, count),
     TideBench.time(p, :partials, start, count), ms}
  )

  if n == 70 do
    for {name, config} <- cases, mode <- [:direct, :interpolated] do
      opts = [tides: [coefficient_epoch: Epoch.new!(0, :tt), evaluation: mode] ++ config] ++ base
      {:ok, p} = GravityField.prepare(opts, s)
      a = TideBench.time(p, :acceleration, start, count)
      h = TideBench.time(p, :partials, start, count)
      {ms, last} = TideBench.arc(s, opts)
      IO.inspect({backend, name, mode, a, h, ms, TideBench.difference(ref, last)}, width: 240)
    end
  end
end
