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

    checks = result.assumptions.reference_data_checks

    assert [%{check: :element_age, measurement: %{scenario_id: "vanguard"} = age}] =
             checks.findings

    assert age.min_days == 0 and age.max_days == 90 / 86400
    assert age.catalog_number == 5

    for {max_days, expected} <- [{90 / 86400, :ok}, {89 / 86400, :error}] do
      policy = %{
        "sgp4_elements" => %{"element_age" => %{"max_days" => max_days, "on_exceed" => "fail"}}
      }

      assert elem(Runner.run(m.study, Keyword.put(m.run_opts, :reference_data_policy, policy)), 0) ==
               expected
    end

    [scenario_input] = m.study.scenarios

    wrong_scale =
      update_in(scenario_input.initial_state.epoch, &Orbital.Foundation.Epoch.convert!(&1, :tai))

    assert {:error, {:invalid_sgp4_element_age_epochs, "vanguard"}} =
             Runner.run(%{m.study | scenarios: [wrong_scale]}, m.run_opts)

    earlier =
      update_in(scenario_input.initial_state.epoch, &Orbital.Foundation.Epoch.add(&1, -60))

    assert {:ok, back} =
             Runner.ReferenceDataChecks.assess(%{m.study | scenarios: [earlier]}, :nominal, %{})

    assert [%{measurement: %{min_days: before_epoch, max_days: after_epoch}}] = back.findings
    assert before_epoch == -60 / 86400
    assert_in_delta after_epoch, 30 / 86400, 1.0e-12

    assert {:error, {:ambiguous_field, "tle"}} =
             Manifest.from_map(%{
               input
               | "scenarios" => [Map.put(scenario, "initial_state", %{})]
             })

    assert {:error, {:unsupported_field, "tle"}} =
             Manifest.from_map(%{input | "propagator" => "two_body"})
  end
end
