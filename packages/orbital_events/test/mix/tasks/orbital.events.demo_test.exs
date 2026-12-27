defmodule Mix.Tasks.Orbital.Events.DemoTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  test "event catalog demo emits explicit source, timing, contact and budget evidence" do
    directory = Path.join(System.tmp_dir!(), "events-demo-#{System.unique_integer([:positive])}")

    on_exit(fn ->
      File.rm_rf!(directory)
      Mix.Task.reenable("orbital.events.demo")
    end)

    output =
      capture_io(fn ->
        Mix.Task.run("orbital.events.demo", ["--output-dir", directory])
      end)

    assert output =~ "21 event functions"
    r = directory |> Path.join("report.json") |> File.read!() |> :json.decode()
    assert r["status"] == "complete_under_search_policy"
    assert length(r["results"]) == 21

    assert r["source_query_count"] + r["function_evaluation_count"] <=
             r["controls"]["max_evaluations"]

    eclipse = Enum.find(r["results"], &(&1["function"]["id"] == "eclipse.penumbra"))
    assert length(eclipse["events"]) == 4
    assert length(eclipse["condition_windows"]) == 2
    assert Enum.all?(eclipse["events"], &(&1["bracket_width_s"] <= 1.0e-6))
    assert File.read!(Path.join(directory, "README.md")) =~ "Synthetic geometry"
    catalog = directory |> Path.join("catalog.json") |> File.read!() |> :json.decode()
    assert catalog["format"] == "orbital_event_catalog.v1"
    assert length(catalog["families"]) == 25

    assert Enum.filter(
             Enum.map(catalog["families"], & &1["id"]),
             &String.starts_with?(&1, "crosslink_")
           ) == ~w(crosslink_line_of_sight crosslink_constraint crosslink_usable)
  end
end
