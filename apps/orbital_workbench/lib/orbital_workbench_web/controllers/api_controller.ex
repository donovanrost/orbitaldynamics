defmodule OrbitalWorkbenchWeb.ApiController do
  @moduledoc "JSON endpoints for the workbench client. Engine work always goes through the run queue."
  use OrbitalWorkbenchWeb, :controller
  alias OrbitalWorkbench.Workbench
  alias OrbitalWorkbenchWeb.WorkbenchJSON

  action_fallback OrbitalWorkbenchWeb.ApiFallback

  def workspace(conn, _params) do
    json(
      conn,
      WorkbenchJSON.workspace(%{
        spacecraft: Workbench.list_spacecraft(),
        studies: Workbench.list_studies(),
        runs: Workbench.list_runs()
      })
    )
  end

  def show_run(conn, %{"id" => id}) do
    with {:ok, run} <- fetch(fn -> Workbench.get_run!(id) end),
         do: json(conn, WorkbenchJSON.run(run))
  end

  def start_run(conn, %{"id" => study_id}) do
    with {:ok, _study} <- fetch(fn -> Workbench.get_study!(study_id) end),
         {:ok, run} <- Workbench.start_run(study_id) do
      conn |> put_status(:created) |> json(WorkbenchJSON.run_summary(run))
    end
  end

  def create_spacecraft(conn, %{"spacecraft" => params}), do: save_spacecraft(conn, nil, params)

  def update_spacecraft(conn, %{"id" => id, "spacecraft" => params}) do
    with {:ok, _} <- fetch(fn -> Workbench.get_spacecraft!(id) end),
         do: save_spacecraft(conn, id, params)
  end

  def create_study(conn, %{"study" => params}) do
    with {:ok, study} <- Workbench.create_study(params),
         do: conn |> put_status(:created) |> json(WorkbenchJSON.study(study))
  end

  def update_study(conn, %{"id" => id, "study" => params}) do
    with {:ok, _} <- fetch(fn -> Workbench.get_study!(id) end),
         {:ok, study} <- Workbench.update_study(id, params),
         do: json(conn, WorkbenchJSON.study(study))
  end

  def not_found(_conn, _params), do: {:error, :not_found}

  defp save_spacecraft(conn, id, params) do
    with {:ok, craft} <- Workbench.save_spacecraft(id, params) do
      conn
      |> put_status(if(id, do: :ok, else: :created))
      |> json(WorkbenchJSON.spacecraft(craft))
    end
  end

  defp fetch(fun) do
    {:ok, fun.()}
  rescue
    _ in [Ecto.NoResultsError, Ecto.Query.CastError] -> {:error, :not_found}
  end
end
