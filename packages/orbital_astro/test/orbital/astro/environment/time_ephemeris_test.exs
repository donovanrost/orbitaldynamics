defmodule Orbital.Astro.Environment.TimeEphemerisTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Environment.{AnalyticMoon, Ephemeris, EphemerisProvider, TimeEphemeris}
  alias Orbital.Foundation.{Epoch, TimeScale}

  @dir "test/fixtures/time_ephemeris/"
  @kernel_path @dir <> "de440t-excerpt.bsp"
  @lo 817_819_200
  @hi 852_033_600
  @tt 1_000_000_001
  @both 1_000_000_003
  defp window(a, b), do: {Epoch.new!(a), Epoch.new!(b)}

  setup_all do
    {:ok, k} = Ephemeris.load(@kernel_path, label: "DE440t")
    {:ok, p} = TimeEphemeris.prepare(k, window(@lo, @hi))
    %{p: p, k: k}
  end

  test "independent jplephem values and rates, ERFA and round trips at joins and endpoints", %{
    p: p
  } do
    for row <- File.stream!(@dir <> "reference.csv") do
      [time, x, v, erfa] = row |> String.trim() |> String.split(",")
      t = String.to_integer(time)
      assert {:ok, {value, rate}} = TimeEphemeris.value_and_rate(p, t)
      assert {:ok, ^value} = TimeEphemeris.value(p, t)
      assert_in_delta value, String.to_float(x), 5.0e-19
      assert_in_delta rate, String.to_float(v), 3.0e-25

      assert_in_delta TimeScale.tt_minus_tdb(t, :fairhead_bretagnon),
                      -String.to_float(erfa),
                      2.0e-16

      assert_in_delta value, -String.to_float(erfa), 3.0e-8
      assert TimeScale.tt_minus_tdb(t, p) == value
      opts = [tdb_model: p]
      tdb = Epoch.new!(t)
      tt = Epoch.convert!(tdb, :tt, opts)
      assert tt == Epoch.add(Epoch.new!(t, :tt), value)
      assert abs(Epoch.diff(Epoch.convert!(tt, :tdb, opts), tdb)) <= 1.0e-15

      if t > @lo and t < @hi do
        e = Epoch.new!(t, 123_456_789_123_456, :tt)
        converted = Epoch.convert!(e, :tdb, opts)
        assert abs(Epoch.diff(Epoch.convert!(converted, :tt, opts), e)) <= 1.0e-15
        assert Epoch.convert!(Epoch.convert!(e, :tai), :tdb, opts) == converted
      end
    end
  end

  test "physical bounds are inclusive and checked before float projection", %{p: p, k: k} do
    for {a, b} <- [p.tdb, p.tt], {edge, delta} <- [{a, -1}, {b, 1}] do
      dst = if edge.scale == :tt, do: :tdb, else: :tt
      assert {:ok, _} = Epoch.convert(edge, dst, tdb_model: p)
      e = Epoch.add(edge, 0, delta)

      assert {:error, {:outside_time_ephemeris_coverage, _, ^e}} =
               Epoch.convert(e, dst, tdb_model: p)
    end

    assert {:error, :invalid_conversion_options} =
             Epoch.convert(Epoch.new!(@lo), :tt, tdb_model: k)

    before = Epoch.add(elem(p.tdb, 0), 0, -1)

    assert {:error, {:time_ephemeris_gap, ^before, ^before}} =
             TimeEphemeris.prepare(k, {before, elem(p.tdb, 1)})

    assert {:error, {:invalid_tdb_window, _}} = TimeEphemeris.prepare(k, p.tt)
    assert {:error, {:time_ephemeris_gap, _, _}} = TimeEphemeris.prepare(k, window(@lo - 1, @hi))

    assert [{:ok, _}, {:error, {:outside_time_ephemeris_coverage, :tdb, 0}}, {:ok, _}] =
             TimeEphemeris.batch(p, [@lo, 0, @hi])
  end

  test "source pin and model evidence follow the conversion actually used", %{p: p, k: k} do
    assert {:error, {:kernel_digest_mismatch, :file}} =
             Ephemeris.load(@kernel_path, expect_sha256: "bad")

    assert {:ok, copy} =
             Ephemeris.load({:binary, File.read!(@kernel_path)}, expect_sha256: k.sha256)

    assert {:ok, q} = TimeEphemeris.prepare(copy, p.tdb)
    assert q.provenance["prepared_sha256"] == p.provenance["prepared_sha256"]
    assert p.provenance["file_sha256"] == k.sha256
    assert p.provenance["dataset_label"] == "DE440t"
    assert [%{"target" => @tt}] = p.provenance["segments"]
    opts = [tdb_model: p]
    span = {Epoch.new!(@lo + 1, :tt), Epoch.new!(@lo + 10, :tt)}
    {:ok, body} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")
    assert {:ok, moon} = Ephemeris.prepare(body, :moon, :earth, span, time_options: opts)
    assert moon.provenance["tdb_source"] == p.provenance
    query = [seconds_since_j2000: @lo + 5, time_scale: :tt, prepared: moon]

    {:ok, fit} = AnalyticMoon.prepare(span, time_options: opts)
    assert fit.provenance["tdb_source"] == p.provenance
    {:ok, native} = EphemerisProvider.fetch(:position, prepared: fit, tdb_seconds: @lo + 5)
    refute Map.has_key?(native["provenance"], "tdb_source")
    refute Map.has_key?(native["provenance"], "tdb_model")

    for provider <- [EphemerisProvider, AnalyticMoon] do
      assert {:ok, result} = provider.fetch(:position, query ++ [time_options: opts])
      assert result["provenance"]["tdb_model"] == TimeScale.tdb_model_id(p)
      assert result["provenance"]["tdb_source"] == p.provenance
      assert {:ok, fast} = provider.fetch(:position, query)
      refute Map.has_key?(fast["provenance"], "tdb_source")
    end
  end

  # A linear approximation around J2000 over ten seconds.
  @x 9.93071989e-5
  @v -3.35e-10
  defp doubles(xs), do: for(x <- xs, into: <<>>, do: <<x::little-float>>)
  defp pad(bytes), do: bytes <> :binary.copy(<<0>>, 1024 - byte_size(bytes))

  defp prepare(specs) do
    {summaries, {data, free}} =
      Enum.map_reduce(specs, {<<>>, 385}, fn opts, {data, first} ->
        id = Keyword.get(opts, :target, @tt)
        type = Keyword.get(opts, :type, 2)
        center = Keyword.get(opts, :center, 1_000_000_000)
        factor = Keyword.get(opts, :factor, 1)
        x = Keyword.get(opts, :x, @x)

        terms =
          [5, 5, (x + 5 * @v) * factor, 5 * @v * factor, opts[:y] || 0, 0, opts[:z] || 0, 0] ++
            if(type == 3, do: [opts[:vx] || @v, 0, 0, 0, opts[:vz] || 0, 0], else: [])

        next = first + length(terms) + 4

        summary =
          doubles([opts[:lo] || 0, opts[:hi] || 10]) <>
            <<id::little-32, center::little-32, 1::little-32, type::little-32, first::little-32,
              next - 1::little-32>>

        {summary, {data <> doubles(terms ++ [0, 10, length(terms), 1]), next}}
      end)

    header =
      <<"DAF/SPK ", 2::little-32, 6::little-32, 0::480, 2::little-32, 2::little-32,
        free::little-32, "LTL-IEEE">>

    bytes =
      pad(header) <>
        pad(doubles([0, 0, length(specs)]) <> IO.iodata_to_binary(summaries)) <> pad("") <> data

    {:ok, k} = Ephemeris.load({:binary, bytes})
    TimeEphemeris.prepare(k, window(0, 10))
  end

  test "NAIF priority across both ids, including singleton, and independent type 3 Vx" do
    vx = @v + 1.0e-13
    assert {:ok, p} = prepare([[], [lo: 3, hi: 3, target: @both, y: 1, type: 3, vx: vx]])
    assert {:ok, {_, ^vx}} = TimeEphemeris.value_and_rate(p, 3)
    for t <- [2, 4], do: assert({:ok, {_, @v}} = TimeEphemeris.value_and_rate(p, t))
    assert {:ok, _} = prepare([[type: 102], []])
  end

  test "located missing, unsupported, gap, padding and convention errors" do
    assert {:error, {:no_time_ephemeris_segment, _}} = prepare([[target: 10]])

    for {opts, why} <- [
          {[target: 1_000_000_002], :tcg_minus_tcb},
          {[type: 102], :tcb_argument},
          {[type: 103], :tcb_argument},
          {[type: 20], :type},
          {[center: 0], :center}
        ] do
      assert {:error, {:unsupported_time_ephemeris, ^why, %{first: 385}}} = prepare([opts])
    end

    assert {:error, {:time_ephemeris_gap, 3.0, 4.0}} = prepare([[hi: 3], [lo: 4]])

    for opts <- [[y: 1], [target: @both, z: 1], [type: 3, target: @both, vz: 1]] do
      assert {:error, {:nonzero_time_padding, _, 5.0}} = prepare([opts])
    end

    for factor <- [-1, 1 / 86400] do
      assert {:error, {:time_ephemeris_convention, %{tdb_seconds: 2.0, quantity: :value}}} =
               prepare([[], [lo: 2, hi: 2.1, factor: factor]])
    end

    assert {:error, {:time_ephemeris_convention, %{quantity: :rate}}} =
             prepare([[type: 3, vx: -@v]])
  end
end
