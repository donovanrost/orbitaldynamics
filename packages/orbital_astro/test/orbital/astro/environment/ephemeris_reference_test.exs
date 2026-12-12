defmodule Orbital.Astro.Environment.EphemerisReferenceTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Environment.Ephemeris
  alias Orbital.Foundation.{Epoch, Vector3}

  @fixture Path.expand("../../../fixtures/ephemeris", __DIR__)
  @orekit Path.expand(
            "../../../../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_de440/reference.csv",
            __DIR__
          )
  @au 149_597_870.7
  setup_all do
    {:ok, kernel} = Ephemeris.load(Path.join(@fixture, "de440s-excerpt.bsp"), label: "DE440")
    {:ok, kernel: kernel}
  end

  test "matches the published JPL coordinate checks", %{kernel: k} do
    {n, p, v} = testpo(k, Path.join(@fixture, "testpo.440"))

    if System.get_env("EPHEMERIS_REPORT"),
      do: IO.inspect({n, p, v}, label: "Excerpt rows, au, au/day")

    assert n == 13
    assert p <= 1.0e-13
    assert v <= 1.0e-13
  end

  if System.get_env("DE440_KERNEL") && System.get_env("DE440_TESTPO") do
    @tag timeout: :infinity
    test "full caller-supplied JPL checks" do
      {:ok, k} = Ephemeris.load(System.fetch_env!("DE440_KERNEL"))
      {n, p, v} = testpo(k, System.fetch_env!("DE440_TESTPO"))
      IO.inspect({n, p, v}, label: "JPL rows, maximum au and au/day residual")
      assert n > 0 and p <= 1.0e-13 and v <= 1.0e-13
    end
  end

  defp testpo(k, path) do
    File.stream!(path)
    |> Enum.reduce({0, 0.0, 0.0}, fn line, {n, p, v} = acc ->
      case String.split(line) do
        ["440", _, jd, target, center, coord, value]
        when target not in ["14", "15"] and center not in ["14", "15"] ->
          t = (String.to_float(jd) - 2_451_545) * 86_400

          if Enum.any?(k.segments, &(&1.lo <= t and t <= &1.hi)) do
            e = Epoch.new!(t)
            {:ok, h} = Ephemeris.prepare(k, body(target), body(center), {e, e})
            {r, vel} = Ephemeris.state(h, t)
            i = String.to_integer(coord) - 1
            val = if i < 3, do: elem(r, i) / @au, else: elem(vel, i - 3) * 86_400 / @au
            diff = abs(val - String.to_float(value))
            if i < 3, do: {n + 1, max(diff, p), v}, else: {n + 1, p, max(diff, v)}
          else
            acc
          end

        _ ->
          acc
      end
    end)
  end

  defp body(s),
    do:
      Map.get(
        %{"3" => 399, "10" => 301, "11" => 10, "12" => 0, "13" => 3},
        s,
        String.to_integer(s)
      )

  test "native-DE Orekit reference in both axes and time scales", %{kernel: k} do
    handles =
      for body <- [:sun, :moon], axes <- [:icrf, :eci_j2000], into: %{} do
        {:ok, h} =
          Ephemeris.prepare(k, body, :earth, {Epoch.new!(820_497_600), Epoch.new!(850_000_000)},
            axes: axes
          )

        {{body, axes}, h}
      end

    maxima =
      @orekit
      |> File.stream!()
      |> Stream.drop(1)
      |> Enum.reduce(%{}, fn line, acc ->
        [scale, t, body, axes | values] = line |> String.trim() |> String.split(",")
        scale = if scale == "TDB", do: :tdb, else: :utc
        body = if body == "Sun", do: :sun, else: :moon
        axes = if axes == "GCRF", do: :icrf, else: :eci_j2000
        {r, v} = Ephemeris.at(handles[{body, axes}], Epoch.new!(String.to_float(t), scale))

        [ref, vel] =
          values |> Enum.map(&float/1) |> Enum.chunk_every(3) |> Enum.map(&List.to_tuple/1)

        err = {distance(r, ref), distance(v, vel)}

        Map.update(acc, {scale, body, axes}, err, fn {a, b} ->
          {max(a, elem(err, 0)), max(b, elem(err, 1))}
        end)
      end)

    if System.get_env("EPHEMERIS_REPORT"), do: IO.inspect(maxima, label: "Orekit km, km/s")
    assert map_size(maxima) == 8

    for {{scale, body, axes}, {p, v}} <- maxima do
      # TDB comparisons allow for source and floating-point conversion errors.
      # UTC also includes the two geocentric TT/TDB approximations.
      radius = if body == :sun, do: 1.53e8, else: 4.1e5
      speed = if body == :sun, do: 31.0, else: 1.2
      bias = if axes == :eci_j2000, do: 1.5e-12 * radius, else: 0.0
      time = if scale == :utc, do: 30.0e-6 * speed, else: 0.0
      assert p <= 1.0e-6 + bias + time, inspect(maxima)
      assert v < 1.0e-9, inspect(maxima)
    end
  end

  test "rotated and merged lunar state agrees with independent segment evaluation", %{kernel: k} do
    alias Orbital.Astro.EarthOrientation
    e = Epoch.new!(820_500_000)
    win = {Epoch.new!(820_499_900), Epoch.new!(820_500_100)}
    {:ok, moon} = Ephemeris.prepare(k, :moon, :earth, win, axes: :eci_j2000)
    {:ok, a} = Ephemeris.prepare(k, :moon, 3, win)
    {:ok, b} = Ephemeris.prepare(k, :earth, 3, win)
    t = e.seconds_since_j2000
    {r, v} = Ephemeris.state(moon, t)
    {ra, va} = Ephemeris.state(a, t)
    {rb, vb} = Ephemeris.state(b, t)

    rotate = fn x, y ->
      EarthOrientation.position(EarthOrientation.frame_bias(), Vector3.subtract(x, y), :forward)
    end

    assert distance(r, rotate.(ra, rb)) < 4.0e-15 * Vector3.norm(r)
    assert distance(v, rotate.(va, vb)) < 4.0e-15 * Vector3.norm(v)
    # The central difference spans one second, so its units are km/s.
    deriv = Vector3.subtract(Ephemeris.position(moon, t + 0.5), Ephemeris.position(moon, t - 0.5))
    assert distance(deriv, v) < 1.0e-9
  end

  test "geometric Sun agrees with Horizons DE441 at its four UTC samples", %{kernel: k} do
    [file] = Path.wildcard("data/environment/campaign_environment_*.json")
    [source | _] = File.read!(file) |> JSON.decode!() |> Map.fetch!("sources")

    for row <- source["raw_soe_rows"] do
      [jd, _, x, y, z] = String.split(row, ",", trim: true)
      epoch = Epoch.new!((float(jd) - 2_451_545) * 86_400, :utc)
      {:ok, h} = Ephemeris.prepare(k, :sun, :earth, {epoch, epoch}, outputs: :position)
      diff = distance(Ephemeris.at(h, epoch), {float(x), float(y), float(z)})
      if System.get_env("EPHEMERIS_REPORT"), do: IO.inspect(diff, label: "Horizons km")
      assert diff < 0.001, inspect(diff)
    end
  end

  defp distance(a, b), do: Vector3.norm(Vector3.subtract(a, b))
  defp float(s), do: s |> String.trim() |> Float.parse() |> elem(0)
end
