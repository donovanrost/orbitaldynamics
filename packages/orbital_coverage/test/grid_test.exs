defmodule Orbital.Coverage.GridTest do
  use ExUnit.Case, async: true
  alias Orbital.Coverage.Grid
  @surface 510_065_621.72409

  test "global area, equal weights and regional convergence" do
    {cells, _} = Grid.build!(%{"resolution_deg" => 2})
    assert [a] = Enum.uniq(Enum.map(cells, &elem(&1, 2)))
    assert_in_delta a * length(cells), @surface, 0.001
    # Octant and the WGS 84 zone between +/-30 degrees.
    for {region, fraction} <- [
          {%{"polygon" => [[0, 0], [0, 90], [90, 0]]}, 1 / 8},
          {%{"band" => [-30, 30]}, 0.49832125346588}
        ] do
      [coarse, fine] =
        for res <- [13, 0.5] do
          {_, info} = Grid.build!(%{"resolution_deg" => res, "region" => region})
          abs(info["included_area_km2"] / @surface - fraction)
        end

      assert fine < coarse
      assert fine < 0.003
    end
  end

  test "polar and date-line polygons exclude their antipodes" do
    for {vertices, check} <- [
          {[[70, 0], [70, 120], [70, -120]], fn lat, _ -> lat > 69 end},
          {[[10, 170], [10, -170], [-10, -170], [-10, 170]], fn _, lon -> abs(lon) >= 169 end}
        ] do
      {cells, _} = Grid.build!(%{"resolution_deg" => 2, "region" => %{"polygon" => vertices}})
      assert Enum.all?(cells, fn {lat, lon, _} -> check.(lat, lon) end)
    end
  end

  test "invalid weights, empty and ambiguous regions" do
    assert_raise ArgumentError, fn -> Grid.build!(%{"points" => [[0, 0, 0]]}) end

    for region <- [
          %{"band" => [89.999, 90]},
          %{"polygon" => [[0, 0], [0, 180], [30, 0]]},
          %{"polygon" => [[0, 0], [5, 5], [5, 0], [0, 5]]}
        ] do
      assert_raise ArgumentError, fn ->
        Grid.build!(%{"resolution_deg" => 5, "region" => region})
      end
    end
  end
end
