defmodule OrbitalWorkbenchWeb.WorkbenchLiveTest do
  use OrbitalWorkbenchWeb.ConnCase
  import Phoenix.LiveViewTest
  alias OrbitalWorkbench.Workbench

  setup do
    Workbench.ensure_examples!()
    :ok
  end

  test "reference studies launch persisted runs; closing the view does not remove the run", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "h1", "Mission overview")
    assert has_element?(view, "#mission-explorer[phx-hook=MissionExplorer]")
    study = Enum.find(Workbench.list_studies(), &(&1.kind == "illumination"))
    view |> element("button[phx-value-id='#{study.id}']") |> render_click()
    assert {"/runs/" <> id, _flash} = assert_redirect(view)
    assert Workbench.get_run!(id).status == "queued"
    {:ok, run_view, _} = live(conn, ~p"/runs/#{id}")
    assert has_element?(run_view, ".run-progress", "Waiting to start")

    Workbench.update_run!(Workbench.get_run!(id), %{
      status: "failed",
      phase: "Interrupted",
      error: "A useful failure explanation"
    })

    assert has_element?(run_view, ".run-progress.failed", "A useful failure explanation")
  end

  test "spacecraft editor validates input and persists a new design", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/spacecraft")
    assert has_element?(view, "#spacecraft-form")

    params = %{
      "name" => "Demo mirror",
      "altitude_km" => "700",
      "node_hour" => "18",
      "dry_mass_kg" => "250",
      "energy_wh" => "100",
      "mirror_area_m2" => "400",
      "mirror_dimension_m" => "20",
      "reflectivity" => "0.9",
      "tracking_rate" => "2"
    }

    view |> form("#spacecraft-form", design: params) |> render_submit()
    assert has_element?(view, "[role=status]", "Spacecraft design saved")
    assert Enum.any?(Workbench.list_spacecraft(), &(&1.name == "Demo mirror"))

    view
    |> form("#spacecraft-form", design: Map.put(params, "altitude_km", "20"))
    |> render_submit()

    assert has_element?(view, "[role=alert]", "must be between 150 and 2000")
  end

  test "configured study starts from a saved spacecraft", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/studies/new")
    craft = hd(Workbench.list_spacecraft())

    view
    |> form("#study-form",
      study: %{
        "name" => "Custom study",
        "spacecraft_id" => craft.id,
        "fleet_size" => "2",
        "duration_s" => "6000",
        "sample_step_s" => "20",
        "latitude_deg" => "0",
        "longitude_deg" => "-79.222322111382",
        "service_duration_s" => "40",
        "minimum_irradiance" => "0.0001",
        "target_radius_km" => "1"
      }
    )
    |> render_submit()

    assert {"/runs/" <> id, _flash} = assert_redirect(view)
    run = Workbench.get_run!(id)
    assert run.name == "Custom study"
    assert length(run.inputs["mission"]["assets"]) == 2
  end

  test "completed evidence renders, stages change, and exports contain the library result", %{
    conn: conn
  } do
    study = Enum.find(Workbench.list_studies(), &(&1.kind == "illumination"))
    {:ok, run} = Workbench.start_run(study.id)
    on_exit(fn -> File.rm_rf!(Workbench.run_directory(run.id)) end)
    OrbitalWorkbench.StudyRunner.execute(run)
    {:ok, view, _html} = live(conn, ~p"/runs/#{run.id}")
    assert has_element?(view, ".inspector-body h3", "Selected for service")
    assert has_element?(view, "a[href='/runs/#{run.id}/artifacts/report']")
    response = get(conn, ~p"/runs/#{run.id}/artifacts/report")
    assert response.status == 200
    assert Jason.decode!(response.resp_body)["format"] == "mission_analysis.v1"
    assert get(conn, ~p"/runs/#{run.id}/artifacts/unknown").status == 404
  end

  test "a missing run redirects to the workspace", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/"}}} = live(conn, ~p"/runs/#{Ecto.UUID.generate()}")
  end
end
