defmodule Orbital.Components.MassTest do
  use ExUnit.Case, async: true
  alias Orbital.Components.{Catalog, Design, Mass}

  setup_all do
    %{snapshot: Catalog.load!()}
  end

  defp read(name),
    do:
      Application.app_dir(:orbital_components, "priv/examples/#{name}spacecraft_design.json")
      |> File.read!()
      |> JSON.decode!()

  defp build(design, snapshot) do
    with {:ok, entries} <- Design.resolve(design, snapshot),
         do: Mass.build(design, snapshot, entries)
  end

  test "per-unit mass, equipment and allowance growth and system margins", %{snapshot: s} do
    for {prefix, basic, growth, total} <- [
          {"", 94.3825, 7.15575, 121.8459},
          {"conditioned_", 95.9575, 7.23825, 123.8349},
          {"recorder_", 16.525, 3.0775, 23.523},
          {"propulsion_", 45, 0, 45}
        ] do
      {:ok, b} = build(read(prefix), s)
      assert [] == Mass.issues(b)
      assert_in_delta b["totals"]["basic"], basic, 1.0e-10
      assert_in_delta b["totals"]["growth"], growth, 1.0e-10
      assert_in_delta b["totals"]["predicted"], basic + growth, 1.0e-10
      assert_in_delta b["totals"]["system_margin"], total - basic - growth, 1.0e-10
      assert_in_delta b["totals"]["with_system_margin"], total, 1.0e-10
    end

    {:ok, b} = build(read(""), s)
    [packs | _] = b["equipment"]
    assert packs["quantity"] == 2
    assert packs["basic_kg"] == 1.9
    assert packs["source"]["locator"]["row"] == "Pack mass"

    for row <- b["allowances"] ++ b["equipment"] do
      assert row["growth_kg"] ==
               row["basic_kg"] * b["policy"]["growth_policy"]["fractions"][row["category"]]
    end
  end

  test "an installed item needs exactly one mass pin and declared maturity", %{snapshot: s} do
    d = read("")
    [pack | _] = d["instances"]
    [behavior, mass] = pack["bindings"]
    only = put_in(d, ["instances"], [%{pack | "bindings" => [mass]}])
    assert {:ok, %{"equipment" => [_]}} = build(only, s)

    for instance <- [
          %{pack | "bindings" => [behavior]},
          %{pack | "bindings" => [mass, mass]},
          Map.delete(pack, "maturity"),
          %{pack | "maturity" => "undeclared"}
        ] do
      assert {:error, [_ | _]} = build(%{d | "instances" => [instance]}, s)
    end
  end

  test "ECHO payload and service module mass budgets from displayed operands", %{snapshot: s} do
    # ESA CDF ECHO final presentation, slide 14. The displayed structure line gives
    # 365.98 + 73.20 as 439.17, so the printed payload totals differ by a hundredth.
    cases = [
      {[{365.98, 73.20}, {13.20, 0.66}, {43.01, 8.60}, {273, 49.50}, {0.04, 0}],
       [827.18, 165.44, 992.62], 1},
      {[
         {168.33, 29.63},
         {14.76, 2.59},
         {25.80, 1.39},
         {20.40, 4.08},
         {53.40, 2.67},
         {27.72, 2.15},
         {17.80, 0.89},
         {66.67, 13.33},
         {2, 0.40}
       ], [454.01, 90.80, 544.81], 0}
    ]

    source = %{
      "transcription" => "assumed",
      "basis" =>
        "ESA ECHO CDF presentation, slide 14, 22 July 2011. Each row uses the displayed basic and growth masses."
    }

    for {lines, expected, cents} <- cases do
      names =
        for {{basic, growth}, index} <- Enum.with_index(lines),
            do: {"row_#{index}", basic, growth}

      policy = %{
        "growth_policy" => %{
          "fractions" => Map.new(names, fn {key, m, g} -> {key, g / m} end),
          "source" => source
        },
        "system_margin" => %{"fraction" => 0.2, "source" => source},
        "allowances" =>
          Enum.map(names, fn {key, m, _} ->
            %{"name" => key, "category" => key, "basis" => "kg", "value" => m, "source" => source}
          end)
      }

      {:ok, report} = build(%{read("") | "instances" => [], "mass" => policy}, s)

      for {key, published} <- Enum.zip(~w(predicted system_margin with_system_margin), expected),
          do: assert(abs(round(report["totals"][key] * 100) - round(published * 100)) <= cents)
    end
  end
end
