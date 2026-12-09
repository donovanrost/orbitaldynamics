defmodule OrbitalDynamics.Sgp4ManifestTest do
  use ExUnit.Case, async: true
  alias Orbital.Studies.{Manifest, Runner}

  test "study runner dispatches TLE scenarios through the registered backend" do
    tle = File.read!("../orbital_orbit_data/test/fixtures/tle/vanguard.tle")

    scenario = %{
      "id" => "vanguard",
      "spacecraft" => %{"id" => "vanguard", "dry_mass_kg" => 1},
      "tle" => tle,
      "duration_s" => 90,
      "output_step_s" => 60
    }

    input = %{
      "schema_version" => 1,
      "study_id" => "gp",
      "central_body" => "earth",
      "propagator" => "sgp4",
      "outputs" => ["trajectories"],
      "scenarios" => [scenario]
    }

    assert {:ok, m} = Manifest.from_map(input)
    assert {:ok, result} = Runner.run(m.study, m.run_opts)
    assert result.errors == []
    assert length(result.trajectory_results) == 1

    assert {:error, {:ambiguous_field, "tle"}} =
             Manifest.from_map(%{
               input
               | "scenarios" => [Map.put(scenario, "initial_state", %{})]
             })

    assert {:error, {:unsupported_field, "tle"}} =
             Manifest.from_map(%{input | "propagator" => "two_body"})
  end
end
