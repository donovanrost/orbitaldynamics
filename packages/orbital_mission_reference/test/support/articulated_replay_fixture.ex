defmodule Orbital.MissionReference.ArticulatedReplayFixture do
  @moduledoc false
  import ExUnit.Assertions
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionReference.{Attitude.Reference, TransceiverStudy}

  def run(rate, native, pause \\ false) do
    {mission, study} = TransceiverStudy.inputs!(1, 12)

    path = [
      "resources",
      "assets",
      "demo-1",
      Access.at(0),
      "configuration",
      "generation",
      "panels",
      Access.at(0)
    ]

    study =
      update_in(study, path, fn panel ->
        [x, y, _] = panel["normal_body"]
        axis = if x == 0 and y == 0, do: [0, 1, 0], else: [0, 0, 1]

        joint = %{
          "axis_body" => axis,
          "min_deg" => -170,
          "max_deg" => 170,
          "initial_deg" => 0,
          "park_deg" => 0,
          "max_rate_deg_s" => rate,
          "max_accel_deg_s2" => 0.2
        }

        Map.put(panel, "drive", %{"joints" => [joint]})
      end)

    opts = TransceiverStudy.options(mission)
    opts = if native, do: Keyword.put(opts, :path_kernel, :native), else: opts

    {report, stages} = Budget.with_stage_times(fn -> Reference.run!(mission, study, opts) end)
    evaluations = report["attitude_planning"]["resource_feasibility"]["model_evaluation_count"]
    assert is_integer(evaluations) and evaluations > 0

    if native do
      assert Map.get(stages, "battery_native_hold", 0) > 0
      panel_id = get_in(study, path ++ ["id"])
      resources = report["attitude_planning"]["resource_feasibility"]
      [battery | _] = resources["assets"]["demo-1"]["models"]
      [level | _] = battery["levels"]
      assert [angle] = level["final_state"]["arrays"][panel_id]["angles_deg"]
      assert is_number(angle)
    end

    # Barrier after doing the work but before returning the report to the coordinator.
    if pause do
      Process.register(self(), __MODULE__)

      receive do
        :release -> :ok
      after
        60_000 -> raise "worker was never stopped"
      end
    end

    {report, evaluations, :erlang.term_to_binary(report, [:deterministic])}
  end
end
