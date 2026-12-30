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
end
