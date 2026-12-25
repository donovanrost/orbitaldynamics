defmodule Orbital.MissionAnalysis.CircuitFixture do
  @moduledoc false
  def config do
    %{
      "storage" => "equivalent_circuit",
      "series" => 1,
      "parallel" => 1,
      "temperature_k" => 298,
      "initial_soc" => 0.6,
      "max_depth_of_discharge" => 1,
      "charge_converter_efficiency" => 1,
      "discharge_converter_efficiency" => 1,
      "phase_load_w" => %{"activity" => 0},
      "generation" => %{"kind" => "constant", "power_w" => 0},
      "cell" => %{
        "soc" => [0, 1],
        "ocv_v" => [3, 4],
        "entropy_v_k" => [0, 0],
        "capacity_ah" => 1,
        "temperature_k" => [263, 298, 320],
        "reference_k" => 298,
        "min_v" => 3,
        "max_v" => 4,
        "charge_ohm" => [[0.3, 0.3], [0.1, 0.1], [0.1, 0.1]],
        "discharge_ohm" => [[0.3, 0.3], [0.1, 0.1], [0.1, 0.1]],
        "charge_window_k" => [273, 320],
        "discharge_window_k" => [263, 320],
        "charge_a" => 1,
        "discharge_a" => 1
      }
    }
  end
end
