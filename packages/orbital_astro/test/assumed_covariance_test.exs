defmodule Orbital.Astro.AssumedCovarianceTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.AssumedCovariance, as: Rules

  test "daily RTN mean squares against both POD references, including signed endpoints" do
    rules = Rules.bundled()
    assert {:ok, ^rules} = Rules.parse(rules.declaration)
    source = File.read!(Path.join(__DIR__, "fixtures/aida_table6.json")) |> JSON.decode!()
    days = Enum.to_list(-7..-1) ++ Enum.to_list(1..7)

    for {day, index} <- Enum.with_index(days) do
      gr = Enum.at(source["GRACE-1"], index)
      tx = Enum.at(source["TerraSAR-X"], index)

      for age <- [day, day - 0.5 * if(day > 0, do: 1, else: -1)] do
        assert {:ok, e} = Rules.evaluate(rules, 435, 530, 0.002, 98, age)
        assert e.day_bin == day

        Enum.zip([gr, tx, e.sigma_rtn_km])
        |> Enum.each(fn {a, b, s} -> assert_in_delta s * s, (a * a + b * b) / 2, 1.0e-13 end)
      end
    end

    for {age, bin} <- [{-0.0, 1}, {0, 1}, {1.0000001, 2}] do
      assert {:ok, %{day_bin: ^bin}} = Rules.evaluate(rules, 450, 500, 0, 88.5, age)
    end

    for age <- [-7.00001, 7.00001],
        do:
          assert(
            {:unsupported, :outside_calibrated_age} == Rules.evaluate(rules, 450, 500, 0, 89, age)
          )

    for params <- [
          [434.99, 500, 0, 89],
          [450, 530.01, 0, 89],
          [450, 500, 0.0021, 89],
          [450, 500, 0, 98.01],
          [-1, 500, 0, 89],
          [450, 500, 1.1, 89]
        ] do
      assert {:unsupported, :no_independent_age_calibration} =
               apply(Rules, :evaluate, [rules | params] ++ [0])
    end
  end

  test "custom cells reject ambiguous age bins and missing source references" do
    rule = Rules.bundled().declaration
    [cell] = rule["cells"]

    for invalid <- [
          Map.put(cell, "source", "absent"),
          Map.put(cell, "bins", [[1, [1, 2, -1]]]),
          Map.update!(cell, "bins", &Enum.reverse/1),
          Map.update!(cell, "bins", &(&1 ++ &1))
        ] do
      assert {:error, :invalid_covariance_rules} = Rules.parse(%{rule | "cells" => [invalid]})
    end
  end
end
