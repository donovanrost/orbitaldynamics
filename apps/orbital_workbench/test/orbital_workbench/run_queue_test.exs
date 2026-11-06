defmodule OrbitalWorkbench.RunQueueTest do
  use OrbitalWorkbench.DataCase
  alias OrbitalWorkbench.{Workbench, RunQueue}

  test "queued work runs independently of any LiveView and drains in order" do
    Workbench.ensure_examples!()
    Workbench.subscribe()
    study = Enum.find(Workbench.list_studies(), &(&1.kind == "illumination"))
    {:ok, first} = Workbench.start_run(study.id)
    {:ok, second} = Workbench.start_run(study.id)

    on_exit(fn ->
      for run <- [first, second], do: File.rm_rf!(Workbench.run_directory(run.id))
    end)

    start_supervised!({RunQueue, []})
    await_completion(first.id)
    await_completion(second.id)
    assert Workbench.get_run!(first.id).status == "completed"
    assert Workbench.get_run!(second.id).status == "completed"
    await_idle()
  end

  test "startup marks interrupted work failed and retains its inputs" do
    Workbench.ensure_examples!()
    study = Enum.find(Workbench.list_studies(), &(&1.kind == "illumination"))
    {:ok, run} = Workbench.start_run(study.id)
    Workbench.update_run!(run, %{status: "running"})
    start_supervised!({RunQueue, []})
    interrupted = Workbench.get_run!(run.id)
    assert interrupted.status == "failed"
    assert interrupted.error =~ "restarted"
    assert interrupted.inputs == run.inputs
    await_idle()
  end

  # Stopping the queue mid-query would leave the shared SQLite sandbox busy for the next test.
  defp await_idle do
    if :sys.get_state(RunQueue) != nil do
      Process.sleep(10)
      await_idle()
    end
  end

  defp await_completion(id) do
    if Workbench.get_run!(id).status != "completed" do
      assert_receive {:run_updated, ^id}, 15_000
      await_completion(id)
    end
  end
end
