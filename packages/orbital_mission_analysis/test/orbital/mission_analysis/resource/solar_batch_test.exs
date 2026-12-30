defmodule Orbital.MissionAnalysis.Resource.SolarBatchTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray
  alias Orbital.MissionAnalysis.SolarCases

  # Frozen from the scalar evaluator. The separate electrical and eclipse
  # references check the physical equations independently of this regression.
  test "ordered power, regime and stop reasons" do
    expected = [
      [400, 200, 0, 400, :dark],
      [
        400,
        {200.24526032672523, "penumbra", 0.5006381808486187},
        :dark,
        {200.24526032672523, "penumbra", 0.5006381808486187},
        0
      ],
      [{256.21391616393885, "antumbra", 0.6405347904098471}],
      [1600, {:error, :undefined_solar_range}],
      [100, 100, :dark, 100, 0],
      [6.830487627378172, 6.830487627378172, :dark, 6.830487627378172, 0],
      [10.862307260373074, 10.862307260373074, :dark, 10.862307260373074, 0],
      [
        8.578035258127281,
        6.830487627378172,
        5.0088985499085075,
        {:unknown, :solar_operating_envelope}
      ],
      [{:unknown, :solar_temperature_missing}],
      [{:error, :spacecraft_inside_reference_body}],
      [{:unknown, :occultation_depth_order_unresolved}],
      [400],
      [400, {:unknown, :solar_environment_outside_coverage}],
      [{:unknown, :solar_configuration_unknown}]
    ]

    cases = SolarCases.cases()
    assert length(cases) == length(expected)

    for {{c, rows}, values} <- Enum.zip(cases, expected) do
      s = SolarCases.session(c)
      results = Enum.map(rows, &SolarArray.evaluate(&1, s))
      assert SolarArray.evaluate_many(rows, s) === results
      assert length(results) == length(values)

      for {result, value} <- Enum.zip(results, values) do
        case value do
          {:error, _} ->
            assert result == value

          {:unknown, _} ->
            assert result == value

          _ ->
            {w, regime, fraction} =
              case value do
                :dark -> {0, "umbra", 0}
                n when is_number(n) -> {n, "none", 1}
                tuple -> tuple
              end

            assert {:ok, watts, %{"occultation_regime" => ^regime, "visible_fraction" => visible}} =
                     result

            assert_in_delta watts, w, 1.0e-9
            assert_in_delta visible, fraction, 1.0e-12
            if w == 100, do: assert(is_integer(watts))
        end
      end
    end
  end

  test "native prefix stops at the first unsupported sample across chunk boundaries" do
    s = SolarCases.session(SolarCases.finite_config())
    valid = SolarCases.input()
    bad = SolarCases.input({50, 0, 0})
    rows = List.duplicate(valid, 514) ++ [bad, %{valid | epoch_s: 5}]

    {results, stages} =
      Orbital.MissionAnalysis.Budget.with_stage_times(fn -> SolarArray.evaluate_many(rows, s) end)

    assert stages["solar_generation_batch"] == 2

    assert results ===
             List.duplicate(SolarArray.evaluate(valid, s), 514) ++
               [{:unknown, :occultation_depth_order_unresolved}]

    assert SolarArray.evaluate_many([%{valid | epoch_s: 5}, bad], s) == [
             {:error, :solar_input_epoch_mismatch}
           ]

    late = %{valid | interval_end_s: 4001, epoch_s: 5}

    assert SolarArray.evaluate_many([late, bad], s) == [
             {:unknown, :solar_environment_outside_coverage}
           ]
  end

  test "supplied temperature, grazing incidence and channel clipping retain complete rows" do
    for kind <- [:mppt, :det], mask <- [[1, 0.18], [1, 1], [0, 0], [1, 0, 0.5]] do
      c = SolarCases.electrical(kind, mask, true)

      c =
        update_in(
          c,
          ["electrical", "channels", Access.at(0)],
          &Map.merge(&1, %{"max_input_w" => 8, "max_output_w" => 4})
        )

      s = SolarCases.session(c)

      rows =
        for angle <- [0, 30, 89, 90, 150], t <- [190, 301, 405] do
          q = Orbital.Foundation.Quaternion.increment({0, 0, angle})
          Map.put(SolarCases.input({2, 0, 0}, q), :solar_temperatures, %{"wing" => t})
        end

      input = SolarCases.input()
      results = SolarArray.evaluate_many(rows ++ [input, input], s)

      assert results ===
               Enum.map(rows, &SolarArray.evaluate(&1, s)) ++
                 [{:unknown, :solar_temperature_missing}]

      assert Enum.all?(Enum.slice(results, 6, 9), fn {:ok, w, _} -> w == 0 end)
    end
  end

  test "post-life currents and mixed bypass groups use the physical batch inputs" do
    for mask <- [[1, 1], [1, 0.18]] do
      config =
        SolarCases.electrical(:mppt, mask)
        |> put_in(["electrical", "cell", "alpha_il_a_k"], 0)
        |> put_in(["electrical", "cell", "shunt_ohm"], 1.0e6)
        |> put_in(["electrical", "radiation"], %{
          "fluence_1mev_e_cm2" => 1,
          "il_remaining" => 0.001,
          "voc_remaining" => 1
        })

      session = SolarCases.session(config)
      rows = [SolarCases.input(), SolarCases.input()]
      expected = Enum.map(rows, &SolarArray.evaluate(&1, session))
      assert [{:ok, w, _} | _] = expected
      assert w > 0
      assert SolarArray.evaluate_many(rows, session) === expected
    end
  end

  test "cylindrical inverse square retains geocentric margin and topocentric incidence" do
    {c, _} = Enum.at(SolarCases.cases(), 3)
    s = SolarCases.session(c)
    rows = for r <- [{-2, 1, 0}, {-2, 0.999, 0}, {2, 0, 0}, {102, 0, 0}], do: SolarCases.input(r)
    assert SolarArray.evaluate_many(rows, s) === Enum.map(rows, &SolarArray.evaluate(&1, s))
  end
end
