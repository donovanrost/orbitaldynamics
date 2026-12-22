defmodule Orbital.Conjunction.DiagnosticsTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Scenario, StateCovariance}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Conjunction
  alias Orbital.Conjunction.{Disc, Kepler, MaxProbability}
  alias Orbital.Foundation.{Epoch, Frame, Matrix, Spacecraft, StateVector, Vector3}

  @fixtures Path.join(__DIR__, "fixtures")
  defp read(name), do: JSON.decode!(File.read!(Path.join(@fixtures, name)))

  test "finite-disc maxima, overlap limits, bounded scales and nominal side" do
    for row <- read("max_probability.json") do
      [x, z] = row["miss"]
      [sx, sz] = row["sigma"]
      r = row["radius"]
      pc = fn scale -> Disc.probability(x, z, sx * scale, sz * scale, r) end
      encounter = %{radius_km: r, miss_km: {x, z}, sigma_km: {sx, sz}, probability: pc.(1)}
      result = MaxProbability.evaluate(encounter, scale_bounds: {0.5, 2})
      if upper = MaxProbability.upper_bound(encounter), do: assert(upper >= result.probability)
      assert_in_delta result.probability, row["probability"], 1.0e-8 * row["probability"]

      cond do
        is_nil(row["scale"]) ->
          assert result.kind == :zero and result.scale == nil

        row["scale"] == 0 ->
          assert result.kind == :limit_zero_scale and result.scale == 0

        true ->
          assert_in_delta result.scale, row["scale"], 1.0e-6 * row["scale"]
          assert result.probability <= 0.5

          scaled =
            MaxProbability.evaluate(%{
              encounter
              | sigma_km: {sx * 2, sz * 2},
                probability: pc.(2)
            })

          assert_in_delta scaled.scale, result.scale / 2, 1.0e-6 * result.scale
      end

      if pc.(1.001) != pc.(0.999),
        do: assert(pc.(1.001) < pc.(0.999) == (result.region == :dilution))

      assert result.bounded.probability == pc.(result.bounded.scale)
      assert result.bounded.scale == min(max(result.scale || 0.5, 0.5), 2)
    end
  end

  defp state([x, y, z, u, v, w]),
    do: StateVector.new!({x, y, z}, {u, v, w}, Epoch.new!(0), Frame.earth_inertial_j2000())

  defp run(row, bytes) do
    opts = [offset_variation: [centre: :declared_tca], max_probability: true]

    if row["objects"] do
      [{p, a}, {s, b}] =
        Enum.map(row["objects"], fn o -> {state(o["state"]), {:inertial, o["covariance"]}} end)

      Conjunction.assess(p, a, s, b, row["radius_km"], opts)
    else
      {:ok, m} = Orbital.Ccsds.Cdm.decode(bytes[row["id"]], profile: :producer)

      Conjunction.Cdm.assess(m,
        radius_km: row["radius_km"],
        offset_variation: true,
        max_probability: true
      )
    end
  end

  test "published CARA conjunctions against independently propagated dense-grid extrema" do
    bytes =
      File.read!(Path.join(@fixtures, "cara/messages.json.gz"))
      |> :zlib.gunzip()
      |> JSON.decode!()

    rows = read("cara/offset_variation.json")["cases"]
    assert length(rows) == 84

    for row <- rows do
      case run(row, bytes) do
        {:error, :zero_relative_speed} ->
          assert row["reason"] == "zero_relative_speed"

        {:ok, res} ->
          v = res.offset_variation

          if row["reason"] do
            assert Atom.to_string(v.reason) == row["reason"]
          else
            assert v.status == :converged, row["id"]
            assert v.centre_probability == res.probability and v.centre_offset_s == 0.0
            assert_in_delta v.metric, row["metric"], 0.001, row["id"]

            for {actual, expected} <- [{v.minimum, row["minimum"]}, {v.maximum, row["maximum"]}],
                expected >= 1.0e-300,
                do: assert_in_delta(actual, expected, 1.0e-6 * expected, row["id"])

            if row["mc"]["lo95"] && res.probability >= 1.0e-7 &&
                 row["mc"]["lo95"] >= 2.5 * res.probability,
               do: assert(v.exceeds_boundary?, row["id"])

            if String.starts_with?(row["id"], "OmitronTestCase_Test0") do
              n =
                row["id"]
                |> String.split("_")
                |> Enum.at(1)
                |> String.slice(-2, 2)
                |> String.to_integer()

              if n <= 5 do
                expected = Enum.at([0.999, 0.999, 0.091, 0.00573, 0.999], n - 1)
                assert_in_delta res.max_probability.probability, expected, 0.005 * expected
                assert res.max_probability.diluted?
              end
            end
          end
      end
    end
  end

  test "two-body analytic position covariance and velocities agree with numerical forward and reversed arcs" do
    original = state([7200, 100, 2300, -1, 7.8, 0.4])

    factor =
      Matrix.diagonal([0.2, 0.5, 0.03, 0.0003, 0.0005, 0.0002])
      |> List.replace_at(4, [0.0004, 0, 0, 0, 0.0005, 0])

    cov = Matrix.covariance(factor)

    for sign <- [-1, 1] do
      initial = %{original | velocity_km_s: Vector3.scale(original.velocity_km_s, sign)}

      signed =
        Enum.with_index(factor)
        |> Enum.map(fn {row, i} -> Enum.map(row, &(&1 * if(i < 3, do: 1, else: sign))) end)

      {:ok, seed} = StateCovariance.new(initial, {:factor, signed})

      scenario =
        Scenario.new!(:crosscheck, Spacecraft.new!(:satellite, 1), initial, duration_s: 3600)

      {:ok, arc} =
        Numerical.propagate_covariance(
          scenario,
          [{Numerical.Gravity, []}],
          {Numerical.DOP853, [max_step_s: 15]},
          seed,
          times: [3600]
        )

      {:ok, {actual, {:inertial, block}}} = Kepler.at(Kepler.prepare(original, cov), sign * 3600)
      [expected] = arc.trajectory.states
      assert actual.epoch == Epoch.shift(original.epoch, sign * 3600)
      assert Vector3.norm(Vector3.subtract(actual.position_km, expected.position_km)) < 1.0e-7

      assert Vector3.norm(
               Vector3.subtract(actual.velocity_km_s, Vector3.scale(expected.velocity_km_s, sign))
             ) < 1.0e-10

      m = StateCovariance.matrix(hd(arc.covariances))

      for i <- 0..2, j <- 0..2 do
        at = fn i, j -> m |> Enum.at(i) |> Enum.at(j) end

        assert_in_delta elem(elem(block, i), j),
                        at.(i, j),
                        1.0e-10 * :math.sqrt(at.(i, i) * at.(j, j))
      end
    end
  end

  test "two-body minimum and extrema are invariant to a displaced input epoch" do
    rows = read("cara/offset_variation.json")["cases"]
    first = hd(rows)
    bytes = JSON.decode!(:zlib.gunzip(File.read!(Path.join(@fixtures, "cara/messages.json.gz"))))
    {:ok, msg} = Orbital.Ccsds.Cdm.decode(bytes[first["id"]], profile: :producer)

    objects =
      for obj <- Tuple.to_list(msg.objects) do
        st = state(Tuple.to_list(obj.state))
        values = obj.covariance.values

        local =
          for i <- 0..5,
              do:
                for(
                  j <- 0..5,
                  do: elem(values, div(max(i, j) * (max(i, j) + 1), 2) + min(i, j)) / 1.0e6
                )

        {:ok, cov} = StateCovariance.new(st, {:covariance, local})
        {:ok, eci} = StateCovariance.from_local(%{cov | axes: :rtn}, st, nil)
        {st, StateCovariance.matrix(eci)}
      end

    sheet = Enum.find(rows, &(&1["id"] == "Spreadsheet3"))
    sheet_objects = Enum.map(sheet["objects"], fn o -> {state(o["state"]), o["covariance"]} end)

    for {pair, r} <- [{objects, first["radius_km"]}, {sheet_objects, sheet["radius_km"]}] do
      [{p, a}, {s, b}] = pair

      assess = fn p, a, s, b ->
        {:ok, result} =
          Conjunction.assess(p, {:inertial, a}, s, {:inertial, b}, r, offset_variation: true)

        result.offset_variation
      end

      centre = assess.(p, a, s, b)
      assert centre.status == :converged

      for dt <- [-30.0, -3 * centre.half_width_s, 3 * centre.half_width_s, 30.0] do
        [{p, a}, {s, b}] = Enum.map(pair, &advance(&1, dt))
        shifted = assess.(p, a, s, b)
        assert shifted.status == :converged
        assert_in_delta shifted.centre_offset_s, centre.centre_offset_s - dt, 1.0e-6
        assert_in_delta shifted.metric, centre.metric, 1.0e-6

        for key <- [:minimum, :maximum, :centre_probability, :half_width_s],
            do: assert_in_delta(shifted[key], centre[key], 1.0e-6 * centre[key])
      end
    end
  end

  defp advance({state, cov}, dt) do
    sign = if dt < 0, do: -1, else: 1
    reverse = Matrix.diagonal([1, 1, 1, sign, sign, sign])
    seed = %{state | velocity_km_s: Vector3.scale(state.velocity_km_s, sign)}
    scenario = Scenario.new!(:shift, Spacecraft.new!(:satellite, 1), seed, duration_s: abs(dt))

    {:ok, arc} =
      Numerical.propagate_variational_at(
        scenario,
        [{Numerical.Gravity, []}],
        {Numerical.DOP853, [max_step_s: 2]},
        [abs(dt)]
      )

    [out] = arc.trajectory.states
    phi = arc.stm |> hd() |> Enum.chunk_every(6)
    full = Matrix.sandwich(Matrix.multiply(reverse, Matrix.multiply(phi, reverse)), cov)

    symmetric =
      Enum.zip_with(full, Matrix.transpose(full), fn row, col ->
        Enum.zip_with(row, col, fn a, b -> (a + b) / 2 end)
      end)

    {%{
       out
       | epoch: Epoch.shift(state.epoch, dt),
         velocity_km_s: Vector3.scale(out.velocity_km_s, sign)
     }, symmetric}
  end

  test "a stationary maximum of separation cannot centre a Hall interval" do
    p = state([7000, 0, 0, 0, 7, 0])
    s = state([-7000, 0, 0, 0, -7, 0])
    cov = {:inertial, Matrix.identity(6)}
    assert {:ok, res} = Conjunction.assess(p, cov, s, cov, 0.01, offset_variation: true)
    assert res.offset_variation.reason == :tca_refinement_failed
    assert is_number(res.probability)
  end

  test "nominal Pc survives unavailable variation" do
    p = state([7000, 0, 0, 0, 7, 0])
    s = state([7000, 1, 0, 0, 7, 1])

    for {matrix, opts, r, reason} <- [
          {Matrix.identity(3), [], 0.01, :velocity_covariance_required},
          {Matrix.identity(6), [max_evaluations: 2], 0.01, :evaluation_budget_exhausted},
          {Matrix.identity(6), [], 0, :all_underflow},
          {Matrix.diagonal([1.0e-16, 1, 1, 1, 1, 1]), [], 1,
           :projected_covariance_requires_remediation},
          {Matrix.identity(6), [boundary: -1], 0.01, :invalid_variation_options},
          {Matrix.diagonal([1, 1, 0, 1, 1, 1]), [], 0.01, :coppola_bounds_unavailable}
        ] do
      cov = {:inertial, matrix}
      assert {:ok, res} = Conjunction.assess(p, cov, s, cov, r, offset_variation: opts)
      assert is_number(res.probability)
      assert res.offset_variation.reason == reason
    end
  end
end
