defmodule NavigationReplayTest do
  use ExUnit.Case, async: false
  alias Orbital.Foundation.{Epoch, Matrix}
  alias Orbital.Estimation.GNSS
  @root Path.expand("../../../examples/navigation_replay_consumer/src", __DIR__)
  @source Path.expand("../../orbital_estimation/test/fixtures/full_force_pv.csv", __DIR__)

  test "recorded observations reproduce the seed-33 GPS inputs" do
    :rand.seed(:exsss, {317, 419, 33})
    records = NavigationReplay.fixes(@root)
    assert map_size(records) == 11

    for line <- Enum.take(File.stream!(@source), 11) do
      [time | pv] = String.split(String.trim(line), ",")

      %{seconds: s, femtoseconds: 0} =
        Epoch.new!(String.to_integer(time), :utc) |> Epoch.convert!(:gps)

      recorded = Map.fetch!(records, s * 1_000_000_000)

      for {{value, x}, i} <- Enum.with_index(Enum.zip(pv, recorded)) do
        {v, ""} = Float.parse(value)
        noisy = v + :rand.normal() * if(i < 3, do: 0.005, else: 0.00005)
        assert_in_delta x, noisy, 2.0e-15 * max(1.0, abs(x))
      end
    end
  end

  test "independent minute transitions match the versioned navigation trace" do
    NavigationReplay.inputs(@root) |> Enum.map(&NavigationReplay.run/1) |> verify()
  end

  @tag :integration
  test "whole navigation arcs survive changed placement and an explicit retry" do
    OrbitalDynamics.ReplayWorkers.check(NavigationReplay, NavigationReplay.inputs(@root), [
      :orbital_estimation
    ])
    |> verify()
  end

  defp number("-"), do: nil
  defp number("inf"), do: :inf

  defp number(s) do
    {x, ""} = Float.parse(s)
    x
  end

  defp verify(results) do
    expected = File.stream!(Path.join(@root, "expected.txt")) |> Enum.map(&String.split/1)

    rows =
      for result <- results,
          {row, i} <- Enum.with_index(result.rows),
          do: {result.name, to_string(i), row}

    assert length(rows) == length(expected)

    comparisons =
      Enum.zip_with(rows, expected, fn {name, i, row}, fields ->
        [^name, ^i, status, nis, "RecordedEstimate" | rest] = fields
        assert row.status == status, inspect({name, i, row.status, status})
        errors = compare(row.estimate, rest) ++ nis_error(row.nis, number(nis))
        Enum.map(errors, fn {field, err, different} -> {name, i, field, err, different} end)
      end)
      |> List.flatten()

    first = Enum.find(comparisons, &elem(&1, 4))
    above = Enum.find(comparisons, &(elem(&1, 3) > 1.0e-9))

    maxima =
      Enum.group_by(comparisons, &elem(&1, 2), &elem(&1, 3))
      |> Map.new(fn {k, v} -> {k, Enum.max(v)} end)

    assert Map.keys(maxima) |> Enum.sort() == [:factor, :nis, :state]
    margins = for {_, _, %{nis: n}} <- rows, is_float(n), do: abs(n / 20.06 - 1)

    IO.inspect({first, above, maxima, Enum.min(margins)},
      label: "first bit difference, first above 1e-9, maxima, minimum gate margin"
    )

    assert Enum.find(comparisons, &(elem(&1, 3) > 1.0e-6)) == nil
    check_innovation(rows, expected)
  end

  defp nis_error(n, n) when not is_float(n), do: []

  defp nis_error(actual, ref) when is_float(actual) and is_float(ref),
    do: [error(:nis, actual, ref, max(1.0, abs(ref)))]

  defp error(field, x, y, scale), do: {field, abs(x - y) / scale, <<x::float>> != <<y::float>>}

  defp compare(nil, ["Missing", "0", "0"]), do: []

  defp compare(e, [quality, sample, expiry, "1", valid, outcome, nis, tag, last, a, r, m | values]) do
    assert [quality, sample, expiry] == [
             if(e.valid, do: "Valid", else: "Invalid"),
             to_string(e.t),
             to_string(min(e.last + 300_000_000_000, 9_223_372_036_854_775_807))
           ]

    assert [valid, outcome, tag, last, a, r, m] ==
             Enum.map(
               [e.valid, e.outcome, e.t, e.last, e.accepted, e.rejected, e.missing],
               &to_string/1
             )

    {x, l} = orbit(values)

    assert length(e.x) == 6 and length(e.l) == 6

    errors =
      for {{state, ref}, {row, reference}} <- Enum.zip(Enum.zip(e.x, x), Enum.zip(e.l, l)) do
        sigma = :math.sqrt(Matrix.dot(reference, reference))
        assert List.last(row) > 0 and length(row) == length(reference)

        [
          error(:state, state, ref, sigma)
          | Enum.zip_with(row, reference, &error(:factor, &1, &2, sigma))
        ]
      end

    List.flatten(errors) ++ nis_error(e.nis, number(nis))
  end

  defp orbit(values) do
    assert length(values) == 27
    {x, packed} = Enum.split(Enum.map(values, &number/1), 6)
    {l, []} = Enum.map_reduce(1..6, packed, fn n, tail -> Enum.split(tail, n) end)
    {x, l}
  end

  defp check_innovation(rows, expected) do
    prediction = Enum.find(expected, &match?(["prediction", "1" | _], &1))
    {x, l} = orbit(Enum.take(prediction, -27))
    [_, {_, fix} | _] = Enum.sort(NavigationReplay.fixes(@root))
    p = Matrix.covariance(Matrix.expand(l))
    s = Enum.zip_with(p, GNSS.noise(0.005, 0.00005), &Matrix.plus/2)
    sigma = Enum.map(Matrix.diag(s), &:math.sqrt/1)

    {"nominal", "1", %{residual: {raw, innovation}}} =
      Enum.find(rows, &match?({"nominal", "1", _}, &1))

    assert length(raw) == 6 and Matrix.shape?(innovation, 6, 6)

    for {a, b, sd} <- Enum.zip([raw, Matrix.sub(fix, x), sigma]),
        do: assert_in_delta(a, b, sd * 1.0e-6)

    for {row, ref, si} <- Enum.zip([innovation, s, sigma]),
        {a, b, sj} <- Enum.zip([row, ref, sigma]),
        do: assert_in_delta(a, b, si * sj * 1.0e-6)

    for {name, target} <- [
          {"five", 25.0},
          {"hundred", 10000.0},
          {"below", 20.06 * (1 - 1.0e-6)},
          {"above", 20.06 * (1 + 1.0e-6)}
        ] do
      {_, _, row} = Enum.find(rows, &match?({^name, "1", _}, &1))
      assert_in_delta row.nis, target, target * 1.0e-9
    end
  end
end
