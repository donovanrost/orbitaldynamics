defmodule Orbital.Astro.MsisProfileTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.ReferenceData.MsisWeather

  test "prepared indices interpolate without an additional previous-day lag" do
    rows = [[1, 100, 101, 2], [3, 120, 105, 6], [7, 90, 110, 8]]
    p = MsisWeather.profile!(rows)
    assert MsisWeather.lookup(p, 1) == {:ok, {100.0, 101.0, 2.0}}
    assert MsisWeather.model_inputs(p, 2) == {:ok, {110.0, 103.0, 4.0}}
    assert MsisWeather.model_inputs(p, 7) == {:ok, {90.0, 110.0, 8.0}}
    assert MsisWeather.validate_span(p, 7, 1) == :ok
    assert {:error, _} = MsisWeather.validate_span(p, 0, 7)
    assert {:error, _} = MsisWeather.validate_span(p, 1, 8)
    assert MsisWeather.exposure(p, 8, 0) == %{predicted_profile: 6.0, missing: 2.0}
    assert p.identity != MsisWeather.profile!(tl(rows)).identity

    for bad <- [[], tl(tl(rows)), Enum.reverse(rows), rows ++ rows, rows ++ [[10, 0, 10, 0]]] do
      assert_raise ArgumentError, fn -> MsisWeather.profile!(bad) end
    end
  end
end
