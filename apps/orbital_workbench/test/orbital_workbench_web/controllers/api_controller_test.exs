defmodule OrbitalWorkbenchWeb.ApiControllerTest do
  use OrbitalWorkbenchWeb.ConnCase
  alias OrbitalWorkbench.{Catalog, Workbench, StudyRunner}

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

    assert [%{"name" => "Helios · reference mirror", "params" => %{"dry_mass_kg" => 250}}] =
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

  test "run history lists a study's runs newest first with inputs and what changed", %{
    conn: conn
  } do
    study = Enum.find(Workbench.list_studies(), &(&1.kind == "illumination"))
    {:ok, first} = Workbench.start_run(study.id)
    {:ok, second} = Workbench.start_run(study.id)

    on_exit(fn ->
      for r <- [first, second], do: File.rm_rf!(Workbench.run_directory(r.id))
    end)

    StudyRunner.execute(Workbench.get_run!(second.id))

    assert [newest, oldest] =
             conn |> get(~p"/api/studies/#{study.id}/runs") |> json_response(200)

    assert newest["id"] == second.id and oldest["id"] == first.id
    assert newest["status"] == "completed"
    assert newest["stage_count"] == 1
    assert newest["initial_scheduled"] == 1
    assert %{"asset_count" => 1, "request_count" => 1, "duration_s" => 6000} = newest["inputs"]
    # Same study definition, so nothing differs; the first run has nothing to compare with.
    assert newest["changed"] == []
    assert oldest["changed"] == nil
    assert oldest["stage_count"] == 0

    assert conn |> get(~p"/api/studies/#{Ecto.UUID.generate()}/runs") |> json_response(404)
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
    refute Map.has_key?(created["params"], "altitude_km")

    bad =
      conn |> put(~p"/api/spacecraft/#{craft.id}", spacecraft: %{params | "dry_mass_kg" => "-20"})

    assert json_response(bad, 422)["error"] =~ "between 1 and 100000"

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

  test "duplicating a design preserves its assembly and independent bus settings", %{conn: conn} do
    craft = hd(Workbench.list_spacecraft())
    flat = conn |> post(~p"/api/spacecraft/#{craft.id}/duplicate") |> json_response(201)
    assert flat["id"] != craft.id
    assert flat["assembly"] == nil
    assert Workbench.get_spacecraft!(flat["id"]).configuration == craft.configuration

    {:ok, built} = Catalog.build_from_parts(craft)

    assembly =
      built.assembly
      |> put_in(["bus", "structure_mass_kg"], 42)
      |> put_in(["bus", "thermal", "heat_capacity_j_k"], 9000)
      |> put_in(["bus", "serve_during_uplink"], false)
      |> put_in(["targets", "mass_kg"], 500)

    {:ok, built} = Catalog.save_assembly(built, assembly)
    copy = conn |> post(~p"/api/spacecraft/#{built.id}/duplicate") |> json_response(201)
    assert copy["id"] != built.id
    assert copy["name"] == "#{built.name} (copy)"
    assert copy["assembly"] == assembly
    assert Workbench.get_spacecraft!(copy["id"]).configuration == built.configuration

    conn
    |> put(~p"/api/spacecraft/#{copy["id"]}/assembly",
      assembly: put_in(assembly, ["bus", "structure_mass_kg"], 99)
    )
    |> json_response(200)

    assert Workbench.get_spacecraft!(built.id).assembly == assembly

    assert conn
           |> post(~p"/api/spacecraft/#{Ecto.UUID.generate()}/duplicate")
           |> json_response(404)
  end

  test "parts-built designs remain editable after their last payload is removed", %{conn: conn} do
    {:ok, built} = Catalog.build_from_parts(hd(Workbench.list_spacecraft()))
    assembly = Map.put(built.assembly, "parts", [])

    removed =
      conn
      |> put(~p"/api/spacecraft/#{built.id}/assembly", assembly: assembly)
      |> json_response(200)

    refute Map.has_key?(removed["params"], "altitude_km")
    assert removed["params"]["mirror_area_m2"] == nil

    renamed =
      conn
      |> put(~p"/api/spacecraft/#{built.id}",
        spacecraft: Map.put(removed["params"], "name", "Bus without payload")
      )
      |> json_response(200)

    assert renamed["name"] == "Bus without payload"
    assert renamed["compiled"]["payloads"] == %{}
  end

  test "unknown records and API paths return JSON 404s", %{conn: conn} do
    assert conn |> get(~p"/api/runs/#{Ecto.UUID.generate()}") |> json_response(404)
    assert conn |> get(~p"/api/runs/not-a-uuid") |> json_response(404)
    assert conn |> post(~p"/api/studies/#{Ecto.UUID.generate()}/runs") |> json_response(404)
    assert conn |> get("/api/nope") |> json_response(404)
  end
end
