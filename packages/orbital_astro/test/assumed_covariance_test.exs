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
    [cell | _] = rule["cells"]

    for invalid <- [
          Map.put(cell, "source", "absent"),
          Map.put(cell, "bins", [[1, [1, 2, -1]]]),
          Map.update!(cell, "bins", &Enum.reverse/1),
          Map.update!(cell, "bins", &(&1 ++ &1))
        ] do
      assert {:error, :invalid_covariance_rules} = Rules.parse(%{rule | "cells" => [invalid]})
    end
  end

  test "sparse measured bins carry complete support and decline overlapping envelopes" do
    rule = Rules.bundled().declaration
    cell = hd(rule["cells"])

    stats = %{
      "ci95_rtn_km" => [[0, 1], [1, 3], [1, 4]],
      "n_satellites" => 10,
      "n_element_sets" => 40,
      "n_samples" => 100
    }

    bin = Map.merge(stats, %{"day" => -3, "sigma_rtn_km" => [1, 2, 3]})
    measured = %{cell | "bins" => [bin, %{bin | "day" => 1_000_000_000}]}
    assert {:ok, rules} = Rules.parse(%{rule | "cells" => [measured]})

    assert {:ok,
            %{n_samples: 100, n_satellites: 10, n_element_sets: 40, ci95_rtn_km: ci, day_bin: -3}} =
             Rules.evaluate(rules, 450, 500, 0, 89, -2.5)

    assert ci == stats["ci95_rtn_km"]
    assert {:unsupported, :outside_calibrated_age} = Rules.evaluate(rules, 450, 500, 0, 89, 1)

    assert {:ok, overlap} =
             Rules.parse(%{rule | "cells" => [cell, %{measured | "id" => "second"}]})

    assert {:unsupported, :ambiguous_calibration_cell} =
             Rules.evaluate(overlap, 450, 500, 0, 89, 1)

    for bad <-
          Enum.map(Map.keys(stats), &Map.delete(bin, &1)) ++
            [
              %{bin | "n_samples" => 39},
              %{bin | "ci95_rtn_km" => [[1, 0], [1, 2], [1, 2]]},
              %{bin | "day" => 0},
              %{bin | "sigma_rtn_km" => [1, 2, -1]}
            ] do
      assert {:error, :invalid_covariance_rules} =
               Rules.parse(%{rule | "cells" => [%{cell | "bins" => [bad]}]})
    end
  end
end
