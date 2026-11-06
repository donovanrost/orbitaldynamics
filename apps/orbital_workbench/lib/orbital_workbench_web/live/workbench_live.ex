defmodule OrbitalWorkbenchWeb.WorkbenchLive do
  use OrbitalWorkbenchWeb, :live_view
  alias OrbitalWorkbench.Workbench

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Workbench.subscribe()

    {:ok,
     socket
     |> assign(
       page_title: "Orbital Workbench",
       run: nil,
       stage_index: 0,
       selected_request: nil,
       editing_id: nil,
       form_error: nil,
       compare_id: nil,
       compare_run: nil,
       design_form: to_form(design_defaults(nil), as: :design),
       study_form: to_form(study_defaults(), as: :study),
       compare_form: to_form(%{"comparison" => ""}),
       preview: nil
     )
     |> refresh()}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    run = if socket.assigns.live_action == :run, do: Workbench.get_run!(params["id"]), else: nil

    socket =
      assign(socket,
        run: run,
        stage_index: 0,
        selected_request: nil,
        form_error: nil,
        compare_id: nil,
        compare_run: nil
      )

    {:noreply, socket |> assign_preview() |> assign_result()}
  rescue
    _ in [Ecto.NoResultsError, Ecto.Query.CastError] ->
      {:noreply, socket |> put_flash(:error, "Study run not found") |> push_navigate(to: ~p"/")}
  end

  @impl true
  def handle_info({:run_updated, id}, socket) do
    socket = refresh(socket)

    socket =
      if socket.assigns.run && socket.assigns.run.id == id,
        do: assign(socket, run: Workbench.get_run!(id)),
        else: socket

    {:noreply, assign_result(socket)}
  end

  @impl true
  def handle_event("run-study", %{"id" => id}, socket) do
    {:ok, run} = Workbench.start_run(id)
    {:noreply, push_navigate(socket, to: ~p"/runs/#{run.id}")}
  end

  def handle_event("rerun", _, %{assigns: %{run: run}} = socket) do
    # Re-run the captured configuration, even if its source study is later edited.
    {:ok, study} =
      %OrbitalWorkbench.Workbench.Study{}
      |> OrbitalWorkbench.Workbench.Study.changeset(%{
        name: run.name,
        kind: run.kind,
        configuration: run.inputs
      })
      |> OrbitalWorkbench.Repo.insert()

    {:ok, next} = Workbench.start_run(study.id)
    {:noreply, push_navigate(socket, to: ~p"/runs/#{next.id}")}
  end

  def handle_event("stage", %{"index" => index}, socket) do
    {index, ""} = Integer.parse(index)
    last = length(socket.assigns.result["stages"]) - 1

    {:noreply,
     socket
     |> assign(stage_index: max(0, min(index, last)), selected_request: nil)
     |> assign_result()}
  end

  def handle_event("select-request", %{"id" => id}, socket),
    do: {:noreply, assign(socket, selected_request: id)}

  def handle_event("edit-design", %{"id" => id}, socket) do
    craft = Workbench.get_spacecraft!(id)

    {:noreply,
     assign(socket,
       editing_id: id,
       design_form: to_form(design_defaults(craft), as: :design),
       form_error: nil
     )}
  end

  def handle_event("new-design", _, socket),
    do:
      {:noreply,
       assign(socket,
         editing_id: nil,
         design_form: to_form(design_defaults(nil), as: :design),
         form_error: nil
       )}

  def handle_event("save-design", %{"design" => params}, socket) do
    case Workbench.save_spacecraft(socket.assigns.editing_id, params) do
      {:ok, craft} ->
        {:noreply,
         socket
         |> refresh()
         |> assign(
           editing_id: craft.id,
           design_form: to_form(design_defaults(craft), as: :design),
           form_error: nil
         )
         |> put_flash(:info, "Spacecraft design saved")}

      {:error, error} ->
        {:noreply,
         assign(socket, design_form: to_form(params, as: :design), form_error: error_text(error))}
    end
  end

  def handle_event("create-study", %{"study" => params}, socket) do
    case Workbench.create_study(params) do
      {:ok, study} ->
        {:ok, run} = Workbench.start_run(study.id)
        {:noreply, push_navigate(socket, to: ~p"/runs/#{run.id}")}

      {:error, error} ->
        {:noreply,
         assign(socket, study_form: to_form(params, as: :study), form_error: error_text(error))}
    end
  end

  def handle_event("compare", %{"comparison" => id}, socket) do
    other =
      if Enum.any?(socket.assigns.runs, &(&1.id == id && &1.status == "completed")),
        do: Workbench.get_run!(id)

    {:noreply,
     assign(socket,
       compare_id: id,
       compare_run: other,
       compare_form: to_form(%{"comparison" => id})
     )}
  end

  defp refresh(socket),
    do:
      assign(socket,
        spacecraft: Workbench.list_spacecraft(),
        studies: Workbench.list_studies(),
        runs: Workbench.list_runs()
      )

  defp assign_preview(%{assigns: %{preview: nil}} = socket) do
    mission = Workbench.template("reference_illumination")
    prepared = OrbitalDynamics.MissionAnalysis.ReferenceMission.prepare!(mission)

    assign(socket,
      preview: %{
        "mission" => mission,
        "tracks" => OrbitalWorkbench.ResultProjection.tracks(prepared),
        "stages" => [],
        "operations" => nil
      }
    )
  end

  defp assign_preview(socket), do: socket

  defp assign_result(socket) do
    result = if socket.assigns.run, do: socket.assigns.run.result, else: nil

    result =
      result ||
        if(socket.assigns.run,
          do: %{
            "mission" => socket.assigns.run.inputs["mission"],
            "tracks" => [],
            "stages" => [],
            "operations" => nil
          },
          else: socket.assigns.preview
        ) || %{"stages" => []}

    stages = result["stages"] || []
    stage = Enum.at(stages, socket.assigns.stage_index)

    assign(socket,
      result: result,
      stage: stage,
      visualization:
        Jason.encode!(%{
          "result" => Map.drop(result, ["operations"]),
          "stage" => socket.assigns.stage_index,
          "run_id" => if(socket.assigns.run, do: socket.assigns.run.id, else: "preview")
        })
    )
  end

  defp design_defaults(nil),
    do:
      design_defaults(%{
        name: "New mirror spacecraft",
        configuration: hd(Workbench.template("reference_illumination")["assets"])
      })

  defp design_defaults(craft) do
    c = craft.configuration
    p = c["payloads"]["illumination"]

    %{
      "name" => craft.name,
      "altitude_km" => c["altitude_km"],
      "node_hour" => c["local_time_ascending_node_h"],
      "dry_mass_kg" => c["dry_mass_kg"],
      "energy_wh" => c["resource_budgets"]["energy_wh"],
      "mirror_area_m2" => p["mirror_area_m2"],
      "mirror_dimension_m" => p["mirror_max_dimension_m"],
      "reflectivity" => p["reflectivity"],
      "tracking_rate" => p["max_tracking_rate_deg_s"]
    }
  end

  defp study_defaults do
    %{
      "name" => "Illumination trade study",
      "fleet_size" => 1,
      "duration_s" => 6000,
      "sample_step_s" => 20,
      "latitude_deg" => 0,
      "longitude_deg" => -79.222322111382,
      "service_duration_s" => 40,
      "minimum_irradiance" => 0.0001,
      "target_radius_km" => 1
    }
  end

  defp error_text(error) when is_binary(error), do: error
  defp error_text(_), do: "Please check the configuration and try again."
  defp status_label("completed"), do: "Completed"
  defp status_label("running"), do: "Running"
  defp status_label("queued"), do: "Queued"
  defp status_label("failed"), do: "Failed"
  defp status_label(other), do: other |> String.replace("_", " ") |> String.capitalize()
  defp number(nil), do: "—"

  defp number(value) when is_number(value),
    do: :erlang.float_to_binary(value / 1, decimals: 1) |> String.trim_trailing(".0")

  defp completed_count(operations),
    do:
      Enum.count(
        operations["final_accepted_execution_history"]["closed_requests"],
        &(&1["status"] == "completed")
      )

  defp short_id(id), do: String.slice(id, 0, 8)
  defp scheduled(nil), do: 0
  defp scheduled(stage), do: length(stage["activities"])
  defp plan_value(nil), do: 0
  defp plan_value(stage), do: Enum.sum(Enum.map(stage["activities"], & &1["value"]))

  defp selected_request(stage, id),
    do: Enum.find(stage["requests"], &(&1["request_id"] == id)) || List.first(stage["requests"])

  attr :label, :string, required: true
  attr :field, Phoenix.HTML.FormField, required: true
  attr :unit, :string, default: nil
  attr :min, :any, default: nil
  attr :max, :any, default: nil
  attr :type, :string, default: "number"
  attr :step, :string, default: "any"

  defp field(assigns) do
    ~H"""
    <div class="field">
      <label for={@field.id}>{@label}</label>
      <div class="input-wrap">
        <.input
          field={@field}
          class="workbench-input"
          type={@type}
          min={@min}
          max={@max}
          step={if @type == "number", do: @step}
          required
          maxlength={if @type == "text", do: "80"}
        /><span :if={@unit} class="input-unit">{@unit}</span>
      </div>
    </div>
    """
  end
end
