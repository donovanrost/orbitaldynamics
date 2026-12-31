defmodule Orbital.MissionReference.DirectBusFixture do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionReference.{Attitude.Reference, Design.SolarCell, TransceiverStudy}

  def run(soc, native, hold_result \\ false) do
    {mission, study} = TransceiverStudy.inputs!(1, 12)

    study =
      update_in(study, ["resources", "assets", "demo-1"], fn [battery | rest] ->
        [
          %{battery | "configuration" => pack(battery["configuration"]["phase_load_w"], soc)}
          | rest
        ]
      end)

    opts = TransceiverStudy.options(mission)
    opts = if native, do: Keyword.put(opts, :path_kernel, :native), else: opts
    {report, stages} = Budget.with_stage_times(fn -> Reference.run!(mission, study, opts) end)

    if hold_result do
      # Allow the test to lose completed work before the caller receives it.
      Process.register(self(), __MODULE__)

      receive do
        :deliver -> :ok
      after
        60_000 -> raise "result was never collected"
      end
    end

    {:erlang.term_to_binary(report, [:deterministic]), Map.get(stages, "battery_native_hold", 0)}
  end

  defp pack(phases, soc) do
    record =
      Application.app_dir(:orbital_components, "priv/examples/solar_cell.json")
      |> File.read!()
      |> :json.decode()

    string = %{
      "channel" => "main",
      "count" => 4,
      "cells_per_group" => 8,
      "mask" => [1, 0.8],
      "harness_ohm" => 0.08,
      "blocking_v" => 0.35,
      "bypass_v" => 0.5,
      "temperature_k" => 301
    }

    design = %{
      "panels" => [
        %{"id" => "wing", "normal_body" => [1, 0, 0], "area_m2" => 2, "strings" => [string]}
      ],
      "channels" => [%{"id" => "main", "kind" => "battery_bus"}]
    }

    generation =
      SolarCell.configuration!(record, design, %{
        "irradiance" => %{
          "kind" => "inverse_square",
          "reference_distance_km" => 149_597_870,
          "reference_irradiance_w_m2" => 1361
        },
        "solar_radius_km" => 695_700,
        "shadow_model" => "finite_sun",
        "event_search" => %{
          "max_check_step_s" => 20,
          "time_tolerance_s" => 0.01,
          "max_iterations" => 64,
          "max_evaluations" => 100_000
        }
      })

    %{
      "storage" => "equivalent_circuit",
      "series" => 4,
      "parallel" => 4,
      "temperature_k" => 298,
      "initial_soc" => soc,
      "max_depth_of_discharge" => 0.9,
      "phase_load_w" => phases,
      "generation" => generation,
      "cell" => %{
        "soc" => [0, 1],
        "ocv_v" => [3.2, 4.2],
        "entropy_v_k" => [0, 0],
        "capacity_ah" => 50,
        "temperature_k" => [250, 320],
        "reference_k" => 298,
        "min_v" => 3,
        "max_v" => 4.2,
        "charge_ohm" => [[0.05, 0.05], [0.05, 0.05]],
        "discharge_ohm" => [[0.08, 0.08], [0.08, 0.08]],
        "charge_window_k" => [273, 320],
        "discharge_window_k" => [250, 320],
        "charge_a" => 2,
        "discharge_a" => 5,
        "rc" => %{"capacitance_f" => 600, "resistance_ohm" => [0.1, 0.05]}
      }
    }
  end
end
