defmodule Orbital.MissionAnalysis.Resource.ShadowTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray
  alias SolarArray.Electrical
  alias SolarArray.Shadow

  @cell %{
    "reference_k" => 301,
    "reference_w_m2" => 1361,
    "min_k" => 190,
    "max_k" => 405,
    "max_w_m2" => 1700,
    "il_a" => 0.53,
    "voc_v" => 2.72,
    "a_v" => 0.081,
    "series_ohm" => 0.08,
    "shunt_ohm" => 900,
    "alpha_il_a_k" => 0.00032,
    "beta_voc_v_k" => -0.006,
    "iam_b" => 0.035
  }
  @mppt %{
    "kind" => "mppt",
    "id" => "main",
    "min_v" => 0,
    "max_v" => 80,
    "tracking_efficiency" => 1,
    "conversion_efficiency" => 1
  }
  @det %{"kind" => "det_bus", "id" => "main", "bus_v" => 28, "conversion_efficiency" => 1}
  @string %{
    "channel" => "main",
    "count" => 1,
    "cells_per_group" => 8,
    "mask" => [1, 1],
    "harness_ohm" => 0.08,
    "blocking_v" => 0.35,
    "bypass_v" => 0.5,
    "temperature_k" => 301
  }
  @plate %{
    "id" => "mast",
    "frame" => "body",
    "shape" => "plate",
    "center_m" => [0.25, 0.5, 1],
    "axes" => [[1, 0, 0], [0, 1, 0]],
    "size_m" => [0.5, 1]
  }
  def config do
    s =
      Map.merge(@string, %{
        "groups_m" => [[0, 0, 0.5, 1], [0.5, 0, 1, 1]],
        "cell_grid" => [2, 4],
        "copy_pitch_m" => [0, 0]
      })

    panel = %{
      "id" => "wing",
      "normal_body" => [0, 0, 1],
      "origin_body_m" => [0, 0, 0],
      "in_plane_body" => [1, 0, 0],
      "outline_m" => [0, 0, 1, 1],
      "strings" => [s],
      "area_m2" => 1
    }

    %{
      "kind" => "solar_array",
      "shadow_model" => "cylindrical_point_sun",
      "panels" => [panel],
      "structure" => [@plate],
      "group_illumination" => "area_average",
      "solar_irradiance_w_m2" => 1361,
      "event_search" => %{
        "max_check_step_s" => 2,
        "time_tolerance_s" => 0.001,
        "max_iterations" => 32,
        "max_evaluations" => 10000
      },
      "electrical" => %{"cell" => @cell, "channels" => [@mppt]}
    }
  end

  defp sample(c, sun) do
    {:ok, s, _} = SolarArray.prepare(nil, nil, c)
    rows = Enum.map(s.panels, &%{"id" => &1.id, "incidence_cosine" => 1.0})
    {[row], e} = Shadow.apply_masks(s.shadow, sun, rows, s.electrical)
    {watts, _} = Electrical.evaluate(e, [row], 1361, %{})
    {row, watts}
  end

  test "union, front clipping, cell reduction and bypass topology" do
    c = config()
    {row, one} = sample(c, {0, 0, 1})
    assert row["active_lit_fraction"] == 0.5
    assert Enum.map(hd(row["string_copies"])["groups"], & &1["effective_mask"]) == [0.0, 1.0]

    box = %{
      @plate
      | "id" => "bus",
        "shape" => "box",
        "center_m" => [0.25, 0.5, 0],
        "size_m" => [0.5, 1, 1]
    }

    assert {row, one} == sample(%{c | "structure" => [box, @plate]}, {0, 0, 1})
    {half, two} = sample(c, {-0.25, 0, 1})
    assert half["active_lit_fraction"] == 0.5
    assert two > one
    {_, dark} = sample(%{c | "group_illumination" => "minimum_cell"}, {-0.25, 0, 1})
    assert dark == 0.0
    {_, det} = sample(put_in(c, ["electrical", "channels"], [@det]), {0, 0, 1})
    assert det == 0.0
  end

  test "invalid layouts fail before projection" do
    c = config()

    for bad <-
          [
            Map.delete(c, "event_search"),
            %{c | "structure" => [@plate, @plate]},
            put_in(c, ["panels", Access.at(0), "area_m2"], 0.5),
            put_in(c, ["panels", Access.at(0), "in_plane_body"], [0, 0, 1])
          ] ++
            for(
              {k, v} <- [
                {"count", 65},
                {"count", 2},
                {"groups_m", [[0, 0, 0.6, 1], [0.5, 0, 1, 1]]},
                {"groups_m", [[0, 0, 0.5, 1], [0.5, 0, 2, 1]]},
                {"cell_grid", [2, 3]}
              ],
              do: put_in(c, ["panels", Access.at(0), "strings", Access.at(0), k], v)
            ) do
      assert_raise ArgumentError, fn -> SolarArray.prepare(nil, nil, bad) end
    end
  end
end
