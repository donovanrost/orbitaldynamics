defmodule Orbital.MissionAnalysis.SolarCases do
  @moduledoc false
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector}
  alias Orbital.Astro.SphericalScene
  alias Orbital.Astro.Environment.FixedEnvironment
  alias Orbital.Foundation.Pointing
  alias Orbital.Foundation.Quaternion
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray

  def frame, do: Frame.new!(:toy, :toy, :inertial)

  def scene(provider \\ FixedEnvironment) do
    environment =
      FixedEnvironment.new!(frame(), Epoch.new!(0, :tai),
        starts_at_s: 0,
        ends_at_s: 4000,
        sun_direction: {1, 0, 0},
        rotation_rate_rad_s: 0,
        rotation_angle_rad: 0
      )

    SphericalScene.new!(
      CentralBody.new!(:toy, 1, equatorial_radius_km: 1),
      frame(),
      :tai,
      {provider, environment}
    )
  end

  def config do
    %{
      "kind" => "solar_array",
      "shadow_model" => "cylindrical_point_sun",
      "solar_irradiance_w_m2" => 1000,
      "bus_efficiency" => 0.8,
      "panels" => [
        %{"id" => "panel", "area_m2" => 2, "efficiency" => 0.25, "normal_body" => [1, 0, 0]}
      ]
    }
  end

  def input(position \\ {2, 0, 0}, q \\ {1, 0, 0, 0}, t \\ 0) do
    %{
      epoch_s: t,
      interval_start_s: t,
      interval_end_s: t,
      spacecraft_state: StateVector.new!(position, {0, 0, 0}, Epoch.new!(t, :tai), frame()),
      pointing: Pointing.new!(frame(), q),
      phase: "hold",
      mode: %{"name" => "standby", "parameters" => %{"power_load_w" => 100}}
    }
  end

  def session(c \\ config(), context \\ scene()) do
    {:ok, session, _} = SolarArray.prepare(nil, context, c)
    session
  end

  def finite_config do
    Map.merge(config(), %{
      "shadow_model" => "finite_sun",
      "solar_radius_km" => 1,
      "solar_distance_km" => 100,
      "event_search" => %{
        "max_check_step_s" => 0.1,
        "time_tolerance_s" => 0.00001,
        "max_iterations" => 64,
        "max_evaluations" => 10000
      }
    })
  end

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
  @panel %{"id" => "wing", "area_m2" => 1, "normal_body" => [1, 0, 0], "strings" => [@string]}

  def electrical(channel, mask, node \\ false) do
    string = %{@string | "mask" => mask}

    string =
      if node,
        do: Map.put(Map.delete(string, "temperature_k"), "temperature_node", "wing"),
        else: string

    config()
    |> Map.delete("bus_efficiency")
    |> Map.put("panels", [%{@panel | "strings" => [string]}])
    |> Map.put("electrical", %{
      "cell" => @cell,
      "channels" => [if(channel == :mppt, do: @mppt, else: @det)]
    })
  end

  def cases do
    light =
      for {r, i} <-
            Enum.with_index([{2, 0, 0}, {-2, 1.02, 0}, {-2, 0, 0}, {-2, -1.02, 0}, {2, 0, 0}]),
          do: input(r, if(i == 4, do: {0, 0, 0, 1}, else: {1, 0, 0, 0}), i)

    inverse =
      config()
      |> Map.delete("solar_irradiance_w_m2")
      |> Map.merge(%{
        "solar_distance_km" => 102,
        "irradiance" => %{
          "kind" => "inverse_square",
          "reference_distance_km" => 200,
          "reference_irradiance_w_m2" => 1000
        }
      })

    temps =
      for t <- [190, 301, 405, 406], do: Map.put(input(), :solar_temperatures, %{"wing" => t})

    [
      {config(),
       [
         input(),
         input({2, 0, 0}, Quaternion.increment({0, 0, 60})),
         input({2, 0, 0}, {0, 0, 0, 1}),
         input({-2, 1, 0}),
         input({-2, 0, 0})
       ]},
      {finite_config(), light},
      {Map.put(finite_config(), "solar_radius_km", 10), [input({-20, 0, 0})]},
      {inverse, [input(), input({102, 0, 0})]},
      {Map.merge(config(), %{"max_array_input_w" => 100, "bus_efficiency" => 1}), light},
      {electrical(:mppt, [1, 0.18]), light},
      {electrical(:det, [1, 1]), light},
      {electrical(:mppt, [1, 0.18], true), temps},
      {electrical(:mppt, [1, 1], true), [input()]},
      {finite_config(), [input({1, 0, 0})]},
      {finite_config(), [input({50, 0, 0})]},
      {finite_config(), [input({80, 0, 0})]},
      {config(), [input({2, 0, 0}, {1, 0, 0, 0}, 4000), input({2, 0, 0}, {1, 0, 0, 0}, 4001)]},
      {Map.put(config(), "bus_efficiency", :null), [%{input() | epoch_s: 1}]}
    ]
  end
end

defmodule Orbital.MissionAnalysis.SolarWorker do
  @moduledoc false
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray

  def identity do
    path = :filename.join(:code.priv_dir(:orbital_mission_analysis), ~c"solar.so")

    {System.otp_release(), System.version(), :erlang.md5(File.read!(path)),
     for(m <- [SolarArray, SolarArray.Batch, SolarArray.Native], do: m.module_info(:md5))}
  end

  def run(index, {config, rows}, build) do
    if identity() == build do
      session = Orbital.MissionAnalysis.SolarCases.session(config)
      results = SolarArray.evaluate_many(rows, session)
      {index, results}
    else
      {:error, :incompatible_build}
    end
  end
end
