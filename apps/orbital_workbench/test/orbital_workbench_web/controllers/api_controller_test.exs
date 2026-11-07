defmodule OrbitalWorkbenchWeb.ApiControllerTest do
  use OrbitalWorkbenchWeb.ConnCase
  alias OrbitalWorkbench.{Workbench, StudyRunner}

  setup do
    Workbench.ensure_examples!()
    :ok
  end

  test "every client route serves the app shell", %{conn: conn} do
    for path <- ["/", "/runs/#{Ecto.UUID.generate()}"] do
      html = conn |> get(path) |> html_response(200)
      assert html =~ ~s(<div id="app">)
      assert html =~ "/assets/app.js"
    end
  end

  test "workspace lists designs, studies with editable form values, and runs", %{conn: conn} do
    body = conn |> get(~p"/api/workspace") |> json_response(200)
    assert body["library_version"] != ""

    assert [%{"name" => "Helios · reference mirror", "params" => %{"altitude_km" => 600}}] =
             body["spacecraft"]

    illumination = Enum.find(body["studies"], &(&1["kind"] == "illumination"))
    assert illumination["editable"]
    assert illumination["params"]["duration_s"] == 6000
    operations = Enum.find(body["studies"], &(&1["kind"] == "operations"))
    refute operations["editable"]
    assert operations["summary"]["step_count"] == 4
    assert body["runs"] == []
  end

  test "starting a study queues a run that the client can open before and after completion", %{
    conn: conn
  } do
    study = Enum.find(Workbench.list_studies(), &(&1.kind == "illumination"))
    created = conn |> post(~p"/api/studies/#{study.id}/runs") |> json_response(201)
    assert created["status"] == "queued"
    on_exit(fn -> File.rm_rf!(Workbench.run_directory(created["id"])) end)

    queued = conn |> get(~p"/api/runs/#{created["id"]}") |> json_response(200)
    assert queued["stages"] == []
    assert [%{"id" => "demo-1"}] = queued["assets"]

    StudyRunner.execute(Workbench.get_run!(created["id"]))
    done = conn |> get(~p"/api/runs/#{created["id"]}") |> json_response(200)
    assert done["status"] == "completed"
    assert [%{"name" => "Study result", "activities" => [activity]}] = done["stages"]
    assert %{"asset" => "demo-1", "req" => "illumination-demo"} = activity
    assert [%{"p" => [[_t, _lon, _lat, _sun_lon, _sun_lat] | _]}] = done["tracks"]

    assert Enum.map(done["event_types"], & &1["id"]) ==
             ["eclipse", "equator_crossing", "target_darkness", "target_visibility"]

    assert Enum.any?(
             done["events"],
             &(&1["type"] == "equator_crossing" and &1["asset"] == "demo-1")
           )

    assert conn |> get(~p"/runs/#{created["id"]}/artifacts/report") |> response(200)
  end

  test "designs and illumination studies save through the validated boundary", %{conn: conn} do
    craft = hd(Workbench.list_spacecraft())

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

    created = conn |> post(~p"/api/spacecraft", spacecraft: params) |> json_response(201)
    assert created["params"]["altitude_km"] == 700.0

    bad =
      conn |> put(~p"/api/spacecraft/#{craft.id}", spacecraft: %{params | "altitude_km" => "20"})

    assert json_response(bad, 422)["error"] =~ "between 150 and 2000"

    study_params = %{
      "name" => "Custom study",
      "spacecraft_id" => created["id"],
      "fleet_size" => "2",
      "duration_s" => "6000",
      "sample_step_s" => "20",
      "latitude_deg" => "0",
      "longitude_deg" => "-79.222322111382",
      "service_duration_s" => "40",
      "minimum_irradiance" => "0.0001",
      "target_radius_km" => "1"
    }

    study = conn |> post(~p"/api/studies", study: study_params) |> json_response(201)
    assert study["params"]["fleet_size"] == 2
    assert study["params"]["spacecraft_id"] == created["id"]

    updated =
      conn
      |> put(~p"/api/studies/#{study["id"]}", study: %{study_params | "fleet_size" => "3"})
      |> json_response(200)

    assert updated["summary"]["asset_count"] == 3

    operations = Enum.find(Workbench.list_studies(), &(&1.kind == "operations"))
    refused = conn |> put(~p"/api/studies/#{operations.id}", study: study_params)
    assert json_response(refused, 422)["error"] =~ "can't be edited"
  end

  test "unknown records and API paths return JSON 404s", %{conn: conn} do
    assert conn |> get(~p"/api/runs/#{Ecto.UUID.generate()}") |> json_response(404)
    assert conn |> get(~p"/api/runs/not-a-uuid") |> json_response(404)
    assert conn |> post(~p"/api/studies/#{Ecto.UUID.generate()}/runs") |> json_response(404)
    assert conn |> get("/api/nope") |> json_response(404)
  end
end
