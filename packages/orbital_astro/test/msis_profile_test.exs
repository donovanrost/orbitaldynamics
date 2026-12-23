defmodule Orbital.Astro.MsisProfileTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.ReferenceData.MsisWeather

  test "linear profiles restart at knots in either direction, skipping three-hour boundaries" do
    p = MsisWeather.profile!([[0, 100, 100, 2], [86400, 120, 105, 6], [90000, 90, 110, 8]])
    next = &Orbital.Astro.Environment.MsisAtmosphere.next_change({p, nil}, &1, &2)
    assert next.(0, 86400) == 86400
    assert next.(0, 86399) == nil
    assert next.(86400, 90000) == 90000
    assert next.(90000, 0) == 86400
    assert next.(86400, 0) == 0
    assert next.(86401, 86400) == 86400
    assert next.(86400, 1) == nil
    assert next.(90000, 91000) == nil
    assert next.(0, -1) == nil
  end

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

    for bad <- [[], [List.last(rows)], Enum.reverse(rows), rows ++ rows, rows ++ [[10, 0, 10, 0]]] do
      assert_raise ArgumentError, fn -> MsisWeather.profile!(bad) end
    end
  end
end
