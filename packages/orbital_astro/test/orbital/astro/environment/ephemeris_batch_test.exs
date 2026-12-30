defmodule Orbital.Astro.Environment.EphemerisBatchTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.Environment.{AnalyticMoon, AnalyticSun, Ephemeris, EphemerisTime}
  alias Orbital.Astro.Environment.Ephemeris.Native
  alias Orbital.Foundation.Epoch

  @fixture Path.expand("../../../fixtures/ephemeris/de440s-excerpt.bsp", __DIR__)

  defp scalar(h, times) do
    Enum.map(times, fn t ->
      case apply(Ephemeris, h.outputs, [h, t]) do
        {:error, _} = error -> error
        result -> {:ok, result}
      end
    end)
  end

  defp check(h, times) do
    expected = :erlang.term_to_binary(scalar(h, times))
    assert :erlang.term_to_binary(Native.batch(h, times)) == expected
    assert :erlang.term_to_binary(Ephemeris.batch(h, times)) == expected
  end

  defp around(t),
    do: [EphemerisTime.previous_float(t * 1.0), t, EphemerisTime.next_float(t * 1.0)]

  test "DE440 clipped grids, signs, relative observers and record boundaries" do
    {:ok, k} = Ephemeris.load(@fixture)
    step = 345_600
    init = 817_646_400
    lo = init + 7 * step + 10
    hi = init + 21 * step - 10
    win = {Epoch.new!(lo), Epoch.new!(hi)}

    times =
      around(lo) ++
        Enum.flat_map(8..20, &around(init + &1 * step)) ++
        around(hi) ++ [lo, hi + 1, lo, lo + 0.25, :bad, nil, {}, [1], lo]

    for {target, observer} <- [
          sun: :earth,
          moon: :earth,
          mars_barycenter: :earth,
          earth: :moon,
          earth: :earth
        ],
        axes <- [:icrf, :eci_j2000],
        output <- [:position, :state] do
      {:ok, h} = Ephemeris.prepare(k, target, observer, win, axes: axes, outputs: output)
      check(h, List.duplicate(times, 20) |> Enum.concat())
    end
  end

  test "analytic fits before J2000 and scalar recovery" do
    for mod <- [AnalyticSun, AnalyticMoon], output <- [:position, :state] do
      {:ok, h} = mod.prepare({Epoch.new!(-180_000), Epoch.new!(180_000)}, outputs: output)
      check(h, [])
      check(h, Enum.flat_map([-180_000, -172_800, 0, 172_800, 180_000], &around/1))
      check(h, Enum.to_list(-300..300))
      assert Ephemeris.batch(h, -2..2) === scalar(h, -2..2)

      for big <- [9_007_199_254_740_993, -9_007_199_254_740_993, Integer.pow(2, 100)] do
        times = List.duplicate(0, 512) ++ [big]
        assert Native.batch(h, times) == :scalar
        assert Ephemeris.batch(h, times) === scalar(h, times)
      end
    end
  end

  test "arithmetic overflow preserves the scalar exception" do
    {:ok, h} = AnalyticSun.prepare({Epoch.new!(0), Epoch.new!(1)}, outputs: :position)
    [{lo, hi, l, r, [{init, step, first, {{mid, radius, _, v}}}]}] = h.pieces
    coeff = :binary.copy(<<1.7e308::little-float>>, 9)
    grid = {init, step, first, {{mid, radius, coeff, v}}}
    h = %{h | pieces: [{lo, hi, l, r, [grid]}]}
    times = List.duplicate(0, 1024)
    assert Native.batch(h, times) == :scalar
    assert_raise ArithmeticError, fn -> Ephemeris.batch(h, times) end
  end

  defp worker do
    {:ok, peer, _} = :peer.start_link(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_astro])
    {:module, Native} = :peer.call(peer, :code, :ensure_loaded, [Native])
    peer
  end

  @tag :integration
  test "native dispatch survives swapped placement and a lost reply" do
    a = worker()
    b = worker()

    try do
      refute :peer.call(a, :os, :getpid, []) == :peer.call(b, :os, :getpid, [])

      cases =
        for mod <- [AnalyticSun, AnalyticMoon] do
          {:ok, h} = mod.prepare({Epoch.new!(0), Epoch.new!(6000)})
          times = [0, -1, 0, 0.25, 6000] ++ Enum.to_list(1..1024)
          {h, times, :erlang.term_to_binary(scalar(h, times))}
        end

      for {peer, {h, times, expected}} <- Enum.zip([a, b], cases) ++ Enum.zip([b, a], cases) do
        mfa = {Native, :batch, 2}
        1 = :peer.call(peer, :erlang, :trace_pattern, [mfa, true, [:call_count]])
        short = [0, 6001, 0]
        assert :peer.call(peer, Ephemeris, :batch, [h, short]) === scalar(h, short)
        assert {:call_count, 0} = :peer.call(peer, :erlang, :trace_info, [mfa, :call_count])
        result = :peer.call(peer, Ephemeris, :batch, [h, times])
        assert :erlang.term_to_binary(result) == expected
        assert {:call_count, 1} = :peer.call(peer, :erlang, :trace_info, [mfa, :call_count])
      end

      {h, times, expected} = hd(cases)
      _discarded = :peer.call(a, Ephemeris, :batch, [h, times])
      assert :erlang.term_to_binary(:peer.call(b, Ephemeris, :batch, [h, times])) == expected
    after
      :peer.stop(a)
      :peer.stop(b)
    end
  end
end
