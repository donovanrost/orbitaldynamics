defmodule Orbital.Imager.ImagingTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Environment.FixedEnvironment, SphericalScene}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, SurfaceSite}
  alias Orbital.Imager.Models.Imaging
  alias Orbital.MissionAnalysis.{Evaluation, Request, Models.Loads, Path.Result}
  alias Orbital.MissionAnalysis.Resource.{Battery, DataStorage}

  @camera %{
    "focal_length_m" => 0.58,
    "pixel_pitch_m" => 5.5e-6,
    "columns" => 4096,
    "rows" => 3072,
    "bits_per_sample" => 10,
    "idle_power_w" => 2.75,
    "imaging_power_w" => 6.75,
    "max_off_nadir_deg" => 65,
    "max_tracking_rate_deg_s" => 2
  }
  @params %{"minimum_elevation_deg" => 0, "minimum_target_sun_elevation_deg" => 5}
  defp request(lat, lon, params) do
    Request.new!("image", Imaging, SurfaceSite.new!("target", lat, lon, minimum_elevation_deg: 0),
      activity_type: "collect",
      starts_at_s: 0,
      ends_at_s: 60,
      duration_s: 10,
      time_scale: :tai,
      value: 2,
      parameters: params,
      resource_costs: %{}
    )
  end

  defp evaluate(lat, lon, pos, params \\ @params, payload \\ @camera, prior \\ nil) do
    frame = Frame.new!(:analytic, :earth, :inertial)
    epoch = Epoch.new!(0, :tai)

    env =
      FixedEnvironment.new!(frame, epoch,
        sun_direction: {1, 0, 0},
        rotation_rate_rad_s: 0,
        rotation_angle_rad: 0,
        starts_at_s: -10,
        ends_at_s: 10
      )

    scene = SphericalScene.new!(CentralBody.earth(), frame, :tai, {FixedEnvironment, env})
    state = StateVector.new!(pos, {0, 0, 0}, epoch, frame)
    previous = %{state | epoch: Epoch.shift(epoch, -1), position_km: prior || pos}
    {:ok, s, _} = Imaging.prepare(request(lat, lon, params), payload, scene)
    {:ok, e} = Imaging.evaluate(state, previous, s)
    e
  end

  test "independent WGS84 ray intersections and centre finite differences" do
    rows =
      File.read!(Path.join(__DIR__, "fixtures/geometry.csv"))
      |> String.split("\n", trim: true)
      |> tl()

    for row <- rows do
      [
        lat,
        lon,
        x,
        y,
        z,
        elevation,
        range,
        nadir,
        geodetic,
        sun,
        cross,
        along,
        width,
        nearest | edges
      ] =
        String.split(row, ",") |> Enum.map(&String.to_float/1)

      m = evaluate(lat, lon, {x, y, z}).metrics
      assert_in_delta m["slant_range_km"], range, 1.0e-8
      assert_in_delta m["elevation_deg"], elevation, 2.0e-6
      assert_in_delta m["off_nadir_deg"], nadir, 2.0e-6
      assert_in_delta m["target_sun_elevation_deg"], sun, 1.0e-8
      assert_in_delta nadir, geodetic, 0.2
      assert_in_delta m["nominal_center_cross_range_gsd_m"], cross, 1.0e-6
      assert_in_delta m["nominal_center_worst_axis_gsd_m"], along, 1.0e-6
      assert_in_delta m["nominal_swath_km"], width, width * 0.0003
      assert Enum.min(edges) == nearest
      assert nearest >= m["nominal_footprint_minor_km"] / 2 - 1.0e-6
    end
  end

  test "a diagonal rolled towards the limb must intersect WGS84 at every corner" do
    rows =
      File.read!(Path.join(__DIR__, "fixtures/limb.csv"))
      |> String.split("\n", trim: true)
      |> tl()

    for row <- rows do
      [lat, lon, x, y, z, elevation, exact_gap | corners] =
        String.split(row, ",") |> Enum.map(&String.to_float/1)

      check = hd(evaluate(lat, lon, {x, y, z}).checks)
      assert check["id"] == "frame_inside_inscribed_limb"
      assert length(corners) == 4
      assert check["actual"] <= exact_gap and exact_gap - check["actual"] < 0.47
      if Enum.min(corners) == 0, do: refute(check["passed"])
      assert check["passed"] == (elevation >= 10 or (lat == 65 and elevation == 9))
    end
  end

  test "nadir specification, cloud threshold, volume and nominal disk" do
    pos = {6878.137, 0, 0}
    e = evaluate(0, 0, pos)
    assert Evaluation.feasible?(e)
    assert_in_delta e.metrics["nominal_swath_km"], 19.421, 0.001
    assert_in_delta e.metrics["nominal_center_worst_axis_gsd_m"], 4.7414, 0.0001
    assert e.metrics["image_volume_bit"] == 125_829_120
    assert Imaging.expected_value(8, 0.25) == 2

    for {n, fov} <- [{4096, 2.22}, {3072, 1.66}] do
      assert_in_delta SphericalScene.degrees(
                        2 * :math.atan(n * Imaging.payload!(@camera).scale / 2)
                      ),
                      fov,
                      0.01
    end

    cloud = Map.put(@params, "minimum_cloud_free_probability", 0.8)
    assert_raise ArgumentError, fn -> evaluate(0, 0, pos, cloud) end

    for {key, bound} <- [
          {"target_radius_km", e.metrics["nominal_footprint_minor_km"] / 2},
          {"maximum_gsd_m", e.metrics["nominal_center_worst_axis_gsd_m"]}
        ] do
      assert Evaluation.feasible?(evaluate(0, 0, pos, Map.put(@params, key, bound + 0.001))) ==
               (key == "maximum_gsd_m")

      assert Evaluation.feasible?(evaluate(0, 0, pos, Map.put(@params, key, bound - 0.001))) ==
               (key == "target_radius_km")
    end

    refute Evaluation.feasible?(
             evaluate(0, 0, pos, Map.put(cloud, "cloud_free_probability", 0.79))
           )

    assert Evaluation.feasible?(
             evaluate(0, 0, pos, Map.put(cloud, "cloud_free_probability", 0.8))
           )
  end

  test "payload and request limits, horizon, tracking, elevation and daylight" do
    p = {6878.137, 400, 0}
    m = evaluate(0, 0, p).metrics

    for sign <- [-1, 1] do
      off = m["off_nadir_deg"] + sign * 0.01

      assert Evaluation.feasible?(
               evaluate(0, 0, p, Map.put(@params, "maximum_off_nadir_deg", off))
             ) == sign > 0

      assert Evaluation.feasible?(
               evaluate(0, 0, p, @params, Map.put(@camera, "max_off_nadir_deg", off))
             ) == sign > 0

      assert Evaluation.feasible?(
               evaluate(
                 0,
                 0,
                 p,
                 Map.put(@params, "minimum_elevation_deg", m["elevation_deg"] + sign * 0.01)
               )
             ) == sign < 0
    end

    refute Evaluation.feasible?(evaluate(0, 0, p, @params, @camera, {6878.137, 0, 0}))
    refute Evaluation.feasible?(evaluate(0, 180, {-6878.137, 0, 0}))
    low = evaluate(0, 0, {6380, 1000, 0})
    refute hd(low.checks)["passed"]
    assert_raise ArgumentError, fn -> Imaging.payload!(Map.put(@camera, "columns", 0)) end
  end

  test "coarse blocks retain feasible rays at different heights and reject night and excessive tilt" do
    for height <- [-0.5, 0, 5] do
      ground = 6378.137 + height

      session = %{
        prepared_site: {{1, 0, 0}, {ground, 0, 0}, 0},
        min_elevation: 20,
        min_sun_elevation: 5,
        max_off_nadir: 30
      }

      filter = Orbital.Imager.Discovery.filter(session, nil)
      spans = [{0, 30}]

      select = fn y, d, sun ->
        block = {{ground + 500, y, 0}, d, sun, 0.001, false}
        filter.([{{0, 30, block}}], spans)
      end

      assert select.(0, 0, {1, 0, 0}) == spans
      assert select.(500, 500, {1, 0, 0}) == spans
      assert select.(0, 0, {-1, 0, 0}) == []
      assert select.(800, 1, {1, 0, 0}) == []
      assert filter.([{{0, 30, nil}}], spans) == spans
    end
  end

  test "one frame per collection, including split activities, idle and active battery debit" do
    r = request(0, 0, @params)
    asset = %{id: "craft", capabilities: %{Imaging => @camera}}

    base = %{
      "power_load_w" => 10,
      "thermal_heat_w" => 10,
      "payload_power_as_heat" => true,
      "data_rate_bit_s" => 0,
      "downlink_rate_cap_bit_s" => 20_000_000
    }

    path = %{modes: %{"bus" => base}, activity_modes: %{r.id => "bus"}}
    policy = Loads.bind(%{path_constraints: %{assets: %{asset.id => path}}}, [asset], [r])
    bound = policy.path_constraints.assets[asset.id]
    idle = bound.modes["bus"]
    active = bound.modes[bound.activity_modes[r.id]]
    assert idle["power_load_w"] == 12.75
    assert active["power_load_w"] == 16.75
    assert active["thermal_heat_w"] == 16.75
    assert active["data_rate_bit_s"] == 12_582_912
    split = %{r | duration_s: 4, segment: %{request: r}}
    assert Imaging.activity_parameters(split, @camera) == Imaging.activity_parameters(r, @camera)

    {:ok, b, _} =
      Battery.prepare(nil, nil, %{
        "capacity_wh" => 50,
        "initial_wh" => 40,
        "reserve_wh" => 0,
        "charge_efficiency" => 1,
        "discharge_efficiency" => 1,
        "phase_load_w" => %{"activity" => 0},
        "generation" => %{"kind" => "constant", "power_w" => 0}
      })

    {:ok, state, _} = Battery.step(Battery.initial(b), input(active, 0), 10, b)
    assert_in_delta state["energy_wh"], 40 - 16.75 / 360, 1.0e-10

    recorder = %{
      "capacity_bit" => 125_829_120,
      "max_write_bit_s" => 13_000_000,
      "max_read_bit_s" => 20_000_000,
      "downlink_contacts" => [
        %{
          "contact_id" => "pass",
          "starts_at_s" => 20,
          "ends_at_s" => 30,
          "rate_bit_s" => 20_000_000,
          "efficiency" => 1,
          "source" => "test allocation"
        }
      ]
    }

    {:ok, s, _} = DataStorage.prepare(nil, nil, recorder)
    {:ok, full, result} = DataStorage.step(DataStorage.initial(s), input(active, 0), 10, s)
    assert Result.status(result) == "supported"
    assert full["stored_bit"] == 125_829_120
    {:ok, _, overflow} = DataStorage.step(full, input(active, 10), 10, s)
    assert Result.status(overflow) == "violated"
    {:ok, empty, _} = DataStorage.step(full, input(idle, 20), 10, s)
    assert empty["downlinked_bit"] == 125_829_120
    {:ok, _, again} = DataStorage.step(empty, input(active, 30), 10, s)
    assert Result.status(again) == "supported"
    {:ok, slow, _} = DataStorage.prepare(nil, nil, %{recorder | "max_write_bit_s" => 1000})
    {:ok, _, failure} = DataStorage.step(DataStorage.initial(slow), input(active, 0), 10, slow)

    assert Enum.any?(
             failure.checks,
             &(&1.id == "data_storage_write_rate" and &1.status == :violated)
           )
  end

  defp input(params, t), do: %{mode: %{"parameters" => params}, epoch_s: t, phase: "activity"}
end
