defmodule OrbitalWorkbenchWeb.RunsChannelTest do
  use OrbitalWorkbench.DataCase
  import Phoenix.ChannelTest
  alias OrbitalWorkbench.Workbench

  @endpoint OrbitalWorkbenchWeb.Endpoint

  test "run progress is pushed as a summary without inputs or results" do
    Workbench.ensure_examples!()

    {:ok, _, _socket} =
      OrbitalWorkbenchWeb.UserSocket
      |> socket(nil, %{})
      |> subscribe_and_join(OrbitalWorkbenchWeb.RunsChannel, "runs")

    study = Enum.find(Workbench.list_studies(), &(&1.kind == "illumination"))
    {:ok, run} = Workbench.start_run(study.id)
    id = run.id
    assert_push "run_updated", %{id: ^id, status: "queued"} = summary
    refute Map.has_key?(summary, :inputs)

    Workbench.update_run!(run, %{status: "running", phase: "Propagating spacecraft trajectories"})

    assert_push "run_updated", %{
      id: ^id,
      status: "running",
      phase: "Propagating spacecraft trajectories"
    }
  end
end
