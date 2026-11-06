defmodule OrbitalWorkbenchWeb.RunsChannel do
  @moduledoc "Pushes run status and phase changes. Clients fetch full results over HTTP when a run completes."
  use OrbitalWorkbenchWeb, :channel
  alias OrbitalWorkbench.Workbench
  alias OrbitalWorkbenchWeb.WorkbenchJSON

  @impl true
  def join("runs", _payload, socket) do
    Workbench.subscribe()
    {:ok, socket}
  end

  @impl true
  def handle_info({:run_updated, id}, socket) do
    push(socket, "run_updated", WorkbenchJSON.run_summary(Workbench.get_run_summary!(id)))
    {:noreply, socket}
  rescue
    # A run deleted between broadcast and push has nothing left to report.
    Ecto.NoResultsError -> {:noreply, socket}
  end
end
