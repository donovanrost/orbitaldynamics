defmodule Orbital.Studies.CheckpointVMTest do
  use ExUnit.Case, async: false

  @tag :tmp_dir
  test "a fresh VM with a different scheduler count reuses a real propagation", %{tmp_dir: dir} do
    path = Path.join(dir, "checkpoint.json")

    script = """
    alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector}
    alias Orbital.Studies.{Study, Runner}
    {:ok, _} = Application.ensure_all_started(:orbital_studies)
    [path, mode] = System.argv()
    earth = CentralBody.earth()
    state = StateVector.new!({7000.0,0.0,0.0}, {0.0,7.5,0.0}, Epoch.new!(0.0, :tdb), Frame.earth_inertial_j2000())
    scenario = Orbital.Astro.Scenario.new!("orbit", Spacecraft.new!("sat", 250.0), state,
      duration_s: 120.0, output_step_s: 60.0, central_body: earth)
    study = Study.new!("study", [scenario], propagator_opts: [max_step_s: 10.0])
    {:ok, result} = Runner.run(study, manifest: %{sha256: String.duplicate("a",64)},
      checkpoint: %{path: path, mode: String.to_existing_atom(mode)}, batch_propagation: false)
    plan = result.metadata.run["metadata"]["checkpoint"]
    IO.puts("reused=" <> to_string(plan["reused_scenario_count"]))
    """

    for {mode, count, schedulers} <- [{"create", 0, "1"}, {"resume", 1, "2"}] do
      {output, status} =
        System.cmd(
          System.find_executable("elixir"),
          [
            "--erl",
            "+S " <> schedulers,
            "-pa",
            Path.join(Mix.Project.build_path(), "lib/*/ebin"),
            "-e",
            script,
            "--",
            path,
            mode
          ],
          stderr_to_stdout: true
        )

      assert status == 0, output
      assert output =~ "reused=#{count}", output
    end
  end
end
