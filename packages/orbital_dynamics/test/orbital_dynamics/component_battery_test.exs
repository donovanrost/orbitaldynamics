defmodule OrbitalDynamics.ComponentBatteryTest do
  use ExUnit.Case, async: true
  alias Orbital.Components
  alias Orbital.Components.Catalog
  alias Orbital.MissionAnalysis.Resource.Battery

  test "prepare uses derived pack energy from the cited part and operating inputs from the design" do
    catalog = Catalog.load!()
    binding = Map.fetch!(catalog.bindings, {"example.battery_binding", "1"})

    record =
      Catalog.record(catalog, binding["component"]["id"], binding["component"]["record_revision"])

    assert {:ok, %{"capacity_wh" => 48} = parameters} = Components.resolve(binding, record)

    design = %{
      "initial_wh" => 40,
      "reserve_wh" => 8,
      "charge_efficiency" => 0.9,
      "discharge_efficiency" => 0.95,
      "phase_load_w" => %{},
      "generation" => %{"kind" => "constant", "power_w" => 5}
    }

    assert Battery.id() == binding["model"]["id"]
    assert {:ok, _, assumptions} = Battery.prepare(%{}, %{}, Map.merge(design, parameters))
    assert assumptions["capacity_wh"] == 48
    assert assumptions["model"] == binding["model"]["variant"]
  end
end
