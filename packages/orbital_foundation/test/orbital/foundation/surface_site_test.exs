defmodule Orbital.Foundation.SurfaceSiteTest do
  use ExUnit.Case, async: true

  alias Orbital.Foundation.SurfaceSite

  test "creates ground station metadata" do
    assert %SurfaceSite{
             id: :goldstone,
             latitude_deg: 35.2472,
             longitude_deg: -116.7933,
             altitude_km: 1.0,
             minimum_elevation_deg: 10.0
           } =
             SurfaceSite.new!(:goldstone, 35.2472, -116.7933,
               altitude_km: 1.0,
               minimum_elevation_deg: 10.0
             )
  end

  test "defaults priority and validates it" do
    assert %SurfaceSite{priority: 1.0} = SurfaceSite.new!(:a, 0, 0)
    assert %SurfaceSite{priority: 4.0} = SurfaceSite.new!(:a, 0, 0, priority: 4)

    assert_raise ArgumentError, "priority must be a non-negative number", fn ->
      SurfaceSite.new!(:a, 0, 0, priority: -1.0)
    end

    assert_raise ArgumentError, "surface site id is required", fn ->
      SurfaceSite.new!("", 0, 0)
    end
  end

  test "rejects invalid ground station metadata" do
    assert_raise ArgumentError, "latitude_deg must be between -90 and 90", fn ->
      SurfaceSite.new!(:bad, 91.0, 0.0)
    end

    assert_raise ArgumentError, "longitude_deg must be between -180 and 180", fn ->
      SurfaceSite.new!(:bad, 0.0, 181.0)
    end
  end
end
