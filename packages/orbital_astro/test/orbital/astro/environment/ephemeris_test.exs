defmodule Orbital.Astro.Environment.EphemerisTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Environment.{Ephemeris, EphemerisProvider}
  alias Orbital.Foundation.Epoch

  # Two records on [0,4], each containing p(t)={t,2,3}. Type 3 stores
  # deliberately independent velocity coefficients to detect differentiation.
  defp kernel(specs, order \\ :little) do
    {segments, {data, free}} =
      Enum.map_reduce(specs, {<<>>, 385}, fn {id, center, lo, hi, type, frame, offset},
                                             {data, first} ->
        words =
          Enum.flat_map([1, 3], fn mid ->
            [mid, 1, mid + offset, 1, 2, 0, 3, 0] ++
              if type == 3, do: [7, 0, 8, 0, 9, 0], else: []
          end)

        words = words ++ [0, 2, div(length(words), 2), 2]
        next = first + length(words)

        descriptor =
          floats([lo, hi], order) <> ints([id, center, frame, type, first, next - 1], order)

        {descriptor, {data <> floats(words, order), next}}
      end)

    locfmt = if order == :little, do: "LTL-IEEE", else: "BIG-IEEE"

    header =
      "DAF/SPK " <>
        ints([2, 6], order) <>
        String.pad_trailing("synthetic", 60) <> ints([2, 2, free], order) <> locfmt

    ftp = <<"FTPSTR:\r:\n:\r\n:\r", 0, ":", 129, ":", 16, 206, ":ENDFTP">>

    pad(pad(header, 699) <> ftp, 1024) <>
      pad(floats([0, 0, length(specs)], order) <> IO.iodata_to_binary(segments), 1024) <>
      pad("", 1024) <> data
  end

  defp floats(xs, :little), do: for(x <- xs, into: <<>>, do: <<x::little-float>>)
  defp floats(xs, :big), do: for(x <- xs, into: <<>>, do: <<x::big-float>>)
  defp ints(xs, :little), do: for(x <- xs, into: <<>>, do: <<x::little-signed-32>>)
  defp ints(xs, :big), do: for(x <- xs, into: <<>>, do: <<x::big-signed-32>>)
  defp pad(b, n), do: b <> :binary.copy(<<0>>, n - byte_size(b))

  defp change(b, i, value) do
    length = byte_size(value)
    <<a::binary-size(^i), _::binary-size(^length), tail::binary>> = b
    a <> value <> tail
  end

  defp window(lo, hi), do: {Epoch.new!(lo), Epoch.new!(hi)}

  defp prepare(bytes, target, center, lo \\ 0, hi \\ 4) do
    with {:ok, k} <- Ephemeris.load({:binary, bytes}),
         do: Ephemeris.prepare(k, target, center, window(lo, hi))
  end

  @segment {10, 42, 0, 4, 2, 1, 0}
  test "SPK preparation and queries distinguish modelled time from direct TDB and TCB" do
    {:ok, k} = Ephemeris.load({:binary, kernel([@segment])})
    span = {Epoch.new!(1, :tt), Epoch.new!(3, :tt)}
    opts = [tdb_model: :fairhead_bretagnon]
    id = "erfa_dtdb_fairhead_bretagnon_1990"
    assert {:ok, p} = Ephemeris.prepare(k, :sun, 42, span, time_options: opts)
    assert p.provenance["tdb_model"] == id
    assert p.lo == Epoch.to_seconds(Epoch.convert!(elem(span, 0), :tdb, opts))
    epoch = Epoch.new!(2, :tt)
    query = [prepared: p, seconds_since_j2000: 2, time_scale: :tt]
    assert {:ok, precise} = EphemerisProvider.fetch(:position, query ++ [time_options: opts])
    assert precise["provenance"]["tdb_model"] == id
    {{x, 2.0, 3.0}, _} = Ephemeris.at(p, epoch, opts)
    assert precise["position"] == [x, 2.0, 3.0]
    assert {:ok, fast} = EphemerisProvider.fetch(:position, query)
    assert fast["provenance"]["tdb_model"] == "usno_circular_179_eq_2_6"
    refute fast["position"] == precise["position"]
    assert {:ok, native} = Ephemeris.prepare(k, :sun, 42, window(0, 4), time_options: opts)
    refute Map.has_key?(native.provenance, "tdb_model")

    for scale <- [:tdb, :tcb] do
      t = Epoch.convert!(Epoch.new!(2), scale) |> Epoch.to_seconds()

      assert {:ok, result} =
               EphemerisProvider.fetch(:position,
                 prepared: native,
                 seconds_since_j2000: t,
                 time_scale: scale,
                 time_options: opts
               )

      refute Map.has_key?(result["provenance"], "tdb_model")
    end

    top = [tdb_model: {:fairhead_bretagnon, {0, 6300, 50}, 0.25}]

    assert {:error, :observer_requires_single_epoch} =
             Ephemeris.prepare(k, :sun, 42, span, time_options: top)

    assert {:ok, local} = EphemerisProvider.fetch(:position, query ++ [time_options: top])
    refute local["position"] == precise["position"]

    assert {:error, :invalid_conversion_options} =
             EphemerisProvider.fetch(:position, query ++ [time_options: [tdb_model: :bad]])
  end

  test "type 2 derivative, type 3 velocity, boundaries, endian parity and serialization" do
    for type <- [2, 3] do
      handles =
        for order <- [:little, :big] do
          {:ok, p} = prepare(kernel([put_elem(@segment, 4, type)], order), :sun, 42)
          p
        end

      [little, big] = handles
      copy = little |> :erlang.term_to_binary() |> :erlang.binary_to_term()

      for t <- [0, 1.999999, 2, 2.000001, 3, 4] do
        want = {{t * 1.0, 2.0, 3.0}, if(type == 2, do: {1.0, 0.0, 0.0}, else: {7.0, 8.0, 9.0})}
        assert Enum.all?([little, big, copy], &(Ephemeris.state(&1, t) === want))
        assert [{:ok, ^want}] = Ephemeris.Native.batch(copy, [t])
      end

      [a, error, b] = Ephemeris.batch(little, [1, 5, 1])
      assert a == {:ok, Ephemeris.state(little, 1)}
      assert a == b
      assert error == {:error, {:outside_ephemeris_coverage, 10, 42, 5}}
    end
  end

  test "precedence includes singleton overlaps and ignores unsupported ancestors above the common center" do
    data =
      kernel([
        @segment,
        {10, 42, 1, 3, 2, 1, 10},
        {10, 42, 2, 2, 2, 1, 20},
        {42, 99, 0, 4, 21, 7, 0}
      ])

    {:ok, p} = prepare(data, :sun, 42)
    assert for(t <- [0, 1, 2, 3, 4], do: elem(Ephemeris.position(p, t), 0)) == [0, 11, 22, 13, 4]
    times = [0, 1, 2.0 - 2.0e-16, 2, 2.0 + 4.0e-16, 3, 4]
    assert Ephemeris.Native.batch(p, times) == Enum.map(times, &{:ok, Ephemeris.state(p, &1)})
    assert {:error, {:unsupported_frame, 7}} = prepare(data, 10, 99)

    assert {:error, {:unsupported_segment_type, 21, 10, 42}} =
             prepare(kernel([put_elem(@segment, 4, 21)]), 10, 42)

    assert {:error, {:no_ephemeris_path, 10, 50}} = prepare(data, 10, 50)

    assert {:error, {:outside_ephemeris_coverage, 10, 42}} =
             prepare(kernel([put_elem(@segment, 3, 1)]), 10, 42)

    assert {:error, :ephemeris_cycle} =
             prepare(kernel([@segment, {42, 10, 0, 4, 2, 1, 0}]), 10, 50)
  end

  test "malformed kernel headers, summaries, addresses and selected records are typed errors" do
    b = kernel([@segment])

    assert {:ok, _} = prepare(change(b, 699, :binary.copy(<<0>>, 28)), :sun, 42)

    for bytes <- [
          binary_part(b, 0, 2048),
          change(b, 0, "X"),
          change(b, 699, "X"),
          change(b, 88, "BAD-IEEE"),
          change(b, 8, ints([3], :little)),
          change(b, 76, ints([88], :little)),
          change(b, 1024, floats([2], :little)),
          change(b, 1024 + 16, floats([26], :little)),
          change(b, 1024 + 24 + 36, ints([99999], :little)),
          change(b, 1024 + 24 + 32, ints([99999], :little)),
          change(b, 3072 + 8, floats([0], :little)),
          change(b, byte_size(b) - 8, floats([3], :little))
        ] do
      assert {:error, {:malformed_daf, _}} = prepare(bytes, :sun, 42)
    end
  end

  @tag :tmp_dir
  test "prepare binds its file reads to the loaded identity", %{tmp_dir: tmp} do
    path = Path.join(tmp, "local.bsp")
    bytes = kernel([@segment])
    File.write!(path, bytes)

    assert {:error, {:kernel_digest_mismatch, :file}} =
             Ephemeris.load(path, expect_sha256: "wrong")

    {:ok, k} = Ephemeris.load(path)
    File.write!(path, change(bytes, 3088, floats([30], :little)))
    assert {:error, {:kernel_digest_mismatch, _}} = Ephemeris.prepare(k, 10, 42, window(0, 4))
  end

  test "configured capability and products describe the prepared pair" do
    {:ok, h} = prepare(kernel([@segment]), 10, 42)
    opts = [prepared: h, tdb_seconds: 1]

    assert {:ok, cap} =
             Orbital.Astro.Environment.configured_provider_capability(EphemerisProvider, opts)

    assert {:ok, _} = Orbital.Artifact.Catalog.validate(cap)
    assert cap["provenance"]["prepared_sha256"] == h.identity
    assert {:ok, %{"position" => [1.0, 2.0, 3.0]}} = EphemerisProvider.fetch(:position, opts)
    assert {:ok, %{"velocity" => velocity}} = EphemerisProvider.fetch(:velocity, opts)
    assert velocity == [1.0, 0.0, 0.0]
    assert {:ok, %{"sun_direction" => direction}} = EphemerisProvider.fetch(:sun_direction, opts)
    assert_in_delta Enum.sum(Enum.map(direction, &(&1 * &1))), 1.0, 1.0e-15
  end
end
