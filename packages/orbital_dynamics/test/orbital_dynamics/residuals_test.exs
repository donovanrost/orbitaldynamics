defmodule OrbitalDynamics.ResidualsTest do
  use ExUnit.Case, async: true
  alias Orbital.Bench.Validation.Residuals

  test "published calibration is derived from triples in the documented platform order" do
    evidence = Residuals.evidence()
    assert evidence["order"] == ~w(mac arm64 amd64)
    clean = evidence["clean_run"]
    assert Enum.map(evidence["order"], &clean[&1]["build_kind"]) == ~w(incremental clean clean)

    for name <- evidence["order"] do
      assert clean[name]["corpus"] =~ ~r/^[a-f0-9]{64}$/
      assert clean[name]["build_s"] >= 0
      assert clean[name]["run_s"] > 0
    end

    assert evidence["fixtures"] == Residuals.read("../../tools/cross_platform/fixture_basis.json")
    assert Residuals.markdown(evidence) == File.read!("../../docs/cross_platform_residuals.md")

    for {_, row} <- evidence["cases"] do
      assert row["maxima"] == Residuals.maxima(row["changes"])

      for {_, d} <- row["changes"] do
        [_, _, _] = values = d["values"]
        by_platform = Map.new(Enum.zip(evidence["order"], values))

        assert Enum.map(d["pair"], &Map.fetch!(by_platform, &1)) == [
                 Enum.min(values),
                 Enum.max(values)
               ]

        assert d["spread"] > 0
        assert d["spread"] == Enum.max(values) - Enum.min(values)
        assert Residuals.allowance(d) == 4 * d["spread"]
        refute Map.has_key?(d, "allowance")
      end
    end
  end

  test "only measured fields get drift, and ranks must have been observed" do
    baseline = %{"example" => %{"max" => 0.0, "epoch" => 1.0, "id" => "original", "input" => 1.0}}
    metric = %{"values" => [0.0, 0.125, 0.25], "unit" => "m", "spread" => 0.25}
    rank = %{"values" => [1.0, 1.0, 5.0], "unit" => "rank", "spread" => 4.0}
    rows = %{"example" => %{"changes" => %{"max" => metric, "epoch" => rank}}}

    compare = fn key, value ->
      Residuals.compare!(put_in(baseline, ["example", key], value), baseline, rows)
    end

    assert :ok = compare.("max", 0.99)
    assert :ok = compare.("epoch", 5.0)

    for {key, value} <- [
          {"max", 1.01},
          {"epoch", 2.0},
          {"id", "other"},
          {"input", 1.0000000000000002}
        ] do
      assert_raise RuntimeError, fn -> compare.(key, value) end
    end

    bad = put_in(rows, ~w(example changes max spread), 2.0)

    assert_raise RuntimeError, fn ->
      Residuals.compare!(put_in(baseline, ~w(example max), 0.1), baseline, bad)
    end
  end

  test "mismatched inputs and hand-widened fixture tolerances fail" do
    assert_raise RuntimeError, ~r/different validation corpora/, fn ->
      Residuals.measure!(for id <- ~w(a b a), do: %{"corpus" => id})
    end

    report = Residuals.read("study_results/validation_reference_fixtures.json")
    bad = put_in(report, ["reports", Access.at(0), "checks", Access.at(0), "tolerance"], 1.0e-20)

    assert_raise RuntimeError, ~r/unexpected tolerance/, fn ->
      Residuals.check_tolerances!(bad, Residuals.evidence()["fixtures"])
    end
  end
end
