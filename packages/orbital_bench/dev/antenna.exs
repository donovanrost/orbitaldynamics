# From orbital_bench: mix run dev/antenna.exs
defmodule AntennaBench do
  alias Orbital.Foundation.Quaternion
  alias Orbital.Link.{Antenna, Polarization}
  alias Orbital.Link.Antenna.{Mount, Table}
  @rad :math.pi() / 180
  @step 5
  def run do
    directions =
      for i <- 1..100_000 do
        z = (i - 0.5) / 50_000 - 1
        r = :math.sqrt(1 - z * z)
        phi = i * 2.399963229728653
        {r * :math.cos(phi), r * :math.sin(phi), z}
      end

    cosine = Antenna.cosine_hpbw(6, 80, -20)
    gaussian = Antenna.gaussian(20, 20, -25)
    {cut, cut_map} = table(false)
    {grid, grid_map} = table(true)
    q = Quaternion.increment({10, 30, -20})
    mount = Mount.prepare(q)
    reference = Mount.reference(mount, 12)
    rx = {0.2, {0, 1, 0}}

    IO.puts(
      "Elixir #{System.version()} / OTP #{System.otp_release()}, #{:erlang.system_info(:system_architecture)}"
    )

    time("cosine", directions, &Antenna.gain_dbi(cosine, &1))
    time("Gaussian", directions, &Antenna.gain_dbi(gaussian, &1))

    for {name, table, map, full?} <- [
          {"cut", cut, cut_map, false},
          {"grid", grid, grid_map, true}
        ] do
      prepared = time(name, directions, &Antenna.gain_dbi(table, &1))
      baseline = time("#{name} reference", directions, &lookup(map, &1, full?))
      check(prepared, baseline)
    end

    prepared =
      time("mounted gain and polarization", directions, fn v ->
        gain = Antenna.gain_dbi(grid, Mount.direction(mount, v))
        {:ok, t} = Polarization.relative_tilt({0.6, reference}, rx, v)
        gain - Polarization.loss_db(Polarization.plf(0.6, 0.2, t))
      end)

    baseline =
      time("unprepared reference", directions, fn v ->
        gain = lookup(grid_map, Quaternion.rotate(q, v), true)

        ref =
          Quaternion.rotate(
            Quaternion.inverse(q),
            {:math.cos(12 * @rad), :math.sin(12 * @rad), 0}
          )

        {:ok, t} = Polarization.relative_tilt({0.6, ref}, rx, v)
        gain - Polarization.loss_db(Polarization.plf(0.6, 0.2, t))
      end)

    check(prepared, baseline)
  end

  defp table(full?) do
    azimuths = if full?, do: 0..355//@step, else: [0]

    rows =
      for theta <- 0..180//@step, phi <- azimuths do
        gain =
          if theta in [0, 180], do: 1.0, else: 1 + :math.sin(theta * @rad) * :math.cos(phi * @rad)

        {{theta, phi}, gain}
      end

    header = if full?, do: "theta_deg,phi_deg,gain_dbi", else: "theta_deg,gain_dbi"

    body =
      Enum.map_join(rows, "\n", fn {{t, p}, g} ->
        if full?, do: "#{t},#{p},#{g}", else: "#{t},#{g}"
      end)

    {:ok, table} = Table.from_csv(header <> "\n" <> body)
    {table, Map.new(rows)}
  end

  defp lookup(map, {x, y, z}, full?) do
    t = :math.atan2(:math.sqrt(x * x + y * y), z) / @rad
    lo = min(175, trunc(t / @step) * @step)
    f = (t - lo) / @step

    if full? do
      p = :math.fmod(:math.atan2(y, x) / @rad + 360, 360.0)
      left = trunc(p / @step) * @step
      right = rem(left + @step, 360)
      g = (p - left) / @step
      low = (1 - g) * map[{lo, left}] + g * map[{lo, right}]
      high = (1 - g) * map[{lo + @step, left}] + g * map[{lo + @step, right}]
      low * (1 - f) + high * f
    else
      (1 - f) * map[{lo, 0}] + f * map[{lo + @step, 0}]
    end
  end

  defp time(label, directions, fun) do
    runs =
      for _ <- 1..5 do
        :timer.tc(fn -> Enum.reduce(directions, 0.0, fn v, acc -> acc + fun.(v) end) end)
      end

    {us, sum} = Enum.at(Enum.sort(runs), 2)
    IO.puts("#{label}: #{Float.round(us / length(directions), 3)} µs/sample")
    sum
  end

  defp check(a, b) do
    if abs(a - b) > 1.0e-8 * max(1, abs(a)), do: raise("reference checksum differs")
  end
end

AntennaBench.run()
