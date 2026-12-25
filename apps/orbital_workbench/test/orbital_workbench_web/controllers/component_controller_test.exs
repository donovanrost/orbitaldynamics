defmodule OrbitalWorkbenchWeb.ComponentControllerTest do
  use OrbitalWorkbenchWeb.ConnCase
  alias OrbitalWorkbench.{Catalog, Workbench}

  test "conditioned fact choices, exact locations, immutable revisions and validation paths", %{
    conn: conn
  } do
    part = Enum.find(Catalog.list_components(), &(&1.kind == "battery"))
    detail = conn |> get("/api/components/#{part.id}") |> json_response(200)
    assert detail["history"] == ["1"]
    r = detail["record"]

    doc = %{
      "title" => "Bench report",
      "publisher" => "Lab",
      "revision" => "A",
      "origin" => "internal"
    }

    source = %{
      "transcription" => "transcribed",
      "document" => "test",
      "locator" => %{"page" => "2", "row" => "R3"}
    }

    f =
      Map.merge(r["facts"]["capacity_wh"], %{
        "source" => source,
        "conditions" => %{"temperature" => %{"value" => 270, "unit" => "K"}}
      })

    r = r |> put_in(~w(documents test), doc) |> put_in(~w(facts cold), f)
    data = conn |> post("/api/components/options", %{"record" => r}) |> json_response(200)
    ideal = "ideal_energy_balance_v1"
    assert Enum.find(data["options"], &(&1["model"]["variant"] == ideal))["status"] == "ambiguous"
    refute data["selections"][ideal]
    selections = put_in(detail["selections"], [ideal, "capacity_wh", "fact"], "cold")

    created =
      conn
      |> post("/api/components", %{"component" => %{"record" => r, "selections" => selections}})
      |> json_response(201)

    path = "/api/components/" <> created["id"]
    saved = conn |> get(path) |> json_response(200)
    assert saved["record"]["facts"]["cold"] == f
    assert saved["record"]["documents"]["test"] == doc
    assert saved["selections"] == selections
    assert Enum.any?(saved["fidelity"]["bindings"], &(&1["facts"]["cold"]["usage"] == "selected"))
    bad = put_in(saved["record"], ~w(facts cold source document), "missing")
    error = conn |> put(path, %{"component" => %{"record" => bad}}) |> json_response(422)
    assert [%{"path" => "$.facts.cold.source.document"}] = error["issues"]

    revised =
      conn
      |> put(path, %{"component" => %{"record" => saved["record"], "selections" => selections}})
      |> json_response(200)

    assert revised["history"] == ["2", "1"]
    assert revised["record"]["record_revision"] == "2"

    assert conn
           |> put(path, %{"component" => %{"record" => saved["record"]}})
           |> json_response(422)

    assert conn |> get(path) |> json_response(200) == revised
  end

  test "converted mirror requires explicit mass allocation before mission launch", %{conn: conn} do
    Workbench.ensure_examples!()
    craft = hd(Workbench.list_spacecraft())
    {:ok, study} = OrbitalWorkbench.Missions.create_study(%{"design_id" => craft.id})
    built = conn |> post("/api/spacecraft/#{craft.id}/build_from_parts") |> json_response(200)
    assert hd(built["compiled"]["issues"])["line_id"] == "p1"
    assert conn |> post("/api/studies/#{study.id}/runs") |> json_response(422)
    id = hd(built["assembly"]["parts"])["component_id"]

    saved =
      conn
      |> post("/api/spacecraft/#{craft.id}/allocate_mass", %{"component_id" => id, "kg" => 50})
      |> json_response(200)

    assert saved["compiled"]["budgets"]["mass_kg"] == 250
    assert saved["assembly"]["bus"]["structure_mass_kg"] == 200
  end
end
