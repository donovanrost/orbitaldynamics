defmodule OrbitalWorkbenchWeb.ApiController do
  @moduledoc "JSON endpoints for the workbench client. Engine work always goes through the run queue."
  use OrbitalWorkbenchWeb, :controller
  alias OrbitalWorkbench.{Catalog, Workbench, Missions}
  alias OrbitalWorkbench.Missions.Compiler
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

  def run_history(conn, %{"id" => study_id}) do
    with {:ok, _study} <- fetch(fn -> Workbench.get_study!(study_id) end),
         do: json(conn, WorkbenchJSON.run_history(Workbench.run_history(study_id)))
  end

  def start_run(conn, %{"id" => study_id}) do
    with {:ok, _study} <- fetch(fn -> Workbench.get_study!(study_id) end),
         {:ok, run} <- Workbench.start_run(study_id) do
      conn |> put_status(:created) |> json(WorkbenchJSON.run_summary(run))
    end
  end

  def create_spacecraft(conn, %{"spacecraft" => params}), do: save_spacecraft(conn, nil, params)

  def duplicate_spacecraft(conn, %{"id" => id}) do
    with {:ok, craft} <- fetch(fn -> Workbench.get_spacecraft!(id) end),
         {:ok, copy} <- Workbench.duplicate_spacecraft(craft),
         do: conn |> put_status(:created) |> json(WorkbenchJSON.spacecraft(copy))
  end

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

  def create_mission(conn, %{"mission" => params}) do
    with {:ok, study} <- Missions.create_study(params),
         do: conn |> put_status(:created) |> json(WorkbenchJSON.study(study))
  end

  def update_mission_document(conn, %{"id" => id, "document" => doc} = params) do
    with {:ok, study} <- fetch(fn -> Workbench.get_study!(id) end),
         {:ok, study} <- Missions.update_document(study, doc, params["name"]),
         do: json(conn, WorkbenchJSON.study(study))
  end

  def convert_study(conn, %{"id" => id, "design_id" => design_id}) do
    with {:ok, study} <- fetch(fn -> Workbench.get_study!(id) end),
         {:ok, study} <- Missions.convert_study(study, design_id),
         do: json(conn, WorkbenchJSON.study(study))
  end

  def component_options(conn, %{"record" => r}) when is_map(r) do
    record =
      Map.merge(r, %{
        "schema_contract" => "component_record.v1",
        "id" => "team.draft",
        "record_revision" => "1"
      })

    case Orbital.Components.Record.issues(record) do
      [] ->
        json(conn, %{
          options: Catalog.Bindings.options(record),
          selections: Catalog.Bindings.defaults(record)
        })

      issues ->
        {:error, issues}
    end
  end

  def component_options(_, _), do: {:error, "Expected a record."}

  def show_component(conn, %{"id" => id}) do
    with {:ok, c} <- fetch(fn -> Catalog.get_component!(id) end),
         do: json(conn, WorkbenchJSON.component(c))
  end

  def allocate_mass(conn, %{"id" => id, "component_id" => part, "kg" => kg}) do
    with {:ok, craft} <- fetch(fn -> Workbench.get_spacecraft!(id) end),
         {:ok, _} <- fetch(fn -> Catalog.get_component!(part) end),
         {:ok, saved} <- Catalog.allocate_mass(craft, part, kg),
         do: json(conn, WorkbenchJSON.spacecraft(saved))
  end

  def create_component(conn, %{"component" => params}) do
    with {:ok, c} <- OrbitalWorkbench.Catalog.create_component(params),
         do: conn |> put_status(:created) |> json(WorkbenchJSON.component(c))
  end

  def update_component(conn, %{"id" => id, "component" => params}) do
    with {:ok, _} <- fetch(fn -> OrbitalWorkbench.Catalog.get_component!(id) end),
         {:ok, c} <- OrbitalWorkbench.Catalog.update_component(id, params),
         do: json(conn, WorkbenchJSON.component(c))
  end

  def duplicate_component(conn, %{"id" => id}) do
    with {:ok, _} <- fetch(fn -> OrbitalWorkbench.Catalog.get_component!(id) end),
         {:ok, c} <- OrbitalWorkbench.Catalog.duplicate_component(id),
         do: conn |> put_status(:created) |> json(WorkbenchJSON.component(c))
  end

  def delete_component(conn, %{"id" => id}) do
    with {:ok, _} <- fetch(fn -> OrbitalWorkbench.Catalog.get_component!(id) end),
         {:ok, _} <- OrbitalWorkbench.Catalog.delete_component(id),
         do: send_resp(conn, :no_content, "")
  end

  def save_assembly(conn, %{"id" => id, "assembly" => assembly}) do
    with {:ok, craft} <- fetch(fn -> Workbench.get_spacecraft!(id) end),
         {:ok, craft} <- OrbitalWorkbench.Catalog.save_assembly(craft, assembly),
         do: json(conn, WorkbenchJSON.spacecraft(craft))
  end

  # Each preview also says whether detailed planning could fly the design as it would be.
  def preview_parts(conn, %{"id" => id, "remove_line_id" => line_id}) do
    with {:ok, craft} <- fetch(fn -> Workbench.get_spacecraft!(id) end) do
      case Catalog.preview_removal(craft, line_id, &Compiler.detailed_planning/2) do
        nil -> {:error, :not_found}
        preview -> json(conn, preview)
      end
    end
  end

  def preview_parts(conn, %{"id" => id} = params) do
    with {:ok, craft} <- fetch(fn -> Workbench.get_spacecraft!(id) end),
         do:
           json(
             conn,
             Catalog.preview_parts(
               craft,
               params["line_id"],
               params["component_ids"] || [],
               &Compiler.detailed_planning/2
             )
           )
  end

  def build_from_parts(conn, %{"id" => id}) do
    with {:ok, craft} <- fetch(fn -> Workbench.get_spacecraft!(id) end),
         {:ok, craft} <- OrbitalWorkbench.Catalog.build_from_parts(craft),
         do: json(conn, WorkbenchJSON.spacecraft(craft))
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
