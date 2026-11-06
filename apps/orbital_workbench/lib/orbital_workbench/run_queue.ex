defmodule OrbitalWorkbench.RunQueue do
  @moduledoc "Single-worker study queue. Browser sessions never own computation processes."
  use GenServer
  import Ecto.Query
  alias OrbitalWorkbench.{Repo, Workbench}
  alias OrbitalWorkbench.Workbench.Run

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  def enqueue, do: GenServer.cast(__MODULE__, :drain)

  @impl true
  def init(_) do
    # A VM restart cannot resume native integration. Queued runs remain resumable.
    Repo.update_all(from(r in Run, where: r.status == "running"),
      set: [
        status: "failed",
        phase: "Interrupted",
        error: "The server restarted during this study. Start a new run to retry."
      ]
    )

    send(self(), :drain)
    {:ok, nil}
  end

  @impl true
  def handle_cast(:drain, state), do: {:noreply, drain(state)}

  @impl true
  def handle_info(:drain, state), do: {:noreply, drain(state)}

  def handle_info({ref, _result}, %{task: %{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    Process.cancel_timer(state.timer)
    {:noreply, drain(nil)}
  end

  def handle_info({:DOWN, ref, :process, _, reason}, %{task: %{ref: ref}, id: id} = state) do
    Process.cancel_timer(state.timer)

    Workbench.update_run!(Workbench.get_run!(id), %{
      status: "failed",
      phase: "Run failed",
      error: "Study worker stopped: #{inspect(reason, limit: 5)}"
    })

    {:noreply, drain(nil)}
  end

  def handle_info({:timeout, id}, %{id: id, task: task}) do
    Task.Supervisor.terminate_child(OrbitalWorkbench.StudySupervisor, task.pid)
    Process.demonitor(task.ref, [:flush])

    Workbench.update_run!(Workbench.get_run!(id), %{
      status: "failed",
      phase: "Time limit reached",
      error: "This run exceeded the five-minute demo execution limit."
    })

    {:noreply, drain(nil)}
  end

  def handle_info(_, state), do: {:noreply, state}

  defp drain(nil) do
    case Repo.one(
           from r in Run, where: r.status == "queued", order_by: [asc: r.inserted_at], limit: 1
         ) do
      nil ->
        nil

      run ->
        run =
          Workbench.update_run!(run, %{
            status: "running",
            phase: "Propagating spacecraft trajectories"
          })

        task =
          Task.Supervisor.async_nolink(OrbitalWorkbench.StudySupervisor, fn ->
            OrbitalWorkbench.StudyRunner.execute(run)
          end)

        %{task: task, id: run.id, timer: Process.send_after(self(), {:timeout, run.id}, 300_000)}
    end
  end

  defp drain(state), do: state
end
