defmodule Orbital.MissionReference.VariantClaimsTest do
  use ExUnit.Case, async: true

  alias Orbital.Assurance.ModelValidation
  alias Orbital.MissionAnalysis.Models.Registry
  alias Orbital.MissionReference.Design
  alias Orbital.Reflector.Models.Illumination

  @families ~w(mission_analysis.resource.battery mission_analysis.resource.reaction_wheels
    mission_analysis.resource_generation.solar_array mission_analysis.solar_array_drive
    mission_analysis.model.illumination)

  @variants ~w(ideal_energy_balance_v1 rate_limited_energy_balance_v2 equivalent_circuit_v1
    wheel_array_momentum.v2 body_fixed_solar_array_v1 rated_cell_v2 rated_assembly_v2
    electrical_solar_array_v1 solar_array_drive_v1 flat_mirror_illumination.v1)

  test "each planning variant links its exact claim, with no shared or orphan records" do
    records = ModelValidation.registry()
    declarations = Design.declared_variants()
    covered = Enum.filter(declarations, &(&1["model"]["id"] in @families))
    assert Enum.sort(Enum.map(covered, & &1["model"]["variant"])) == Enum.sort(@variants)

    for declaration <- declarations, id = declaration["validation_record"] do
      assert Map.has_key?(records, id)
    end

    links =
      for declaration <- covered do
        %{"id" => implementation, "variant" => variant} = declaration["model"]
        id = Map.fetch!(declaration, "validation_record")
        assert id == implementation <> "." <> variant

        assert %{
                 "model" => ^variant,
                 "implementation" => ^implementation,
                 "validation_level" => "analysis",
                 "evidence" => [_ | _]
               } = Map.fetch!(records, id)

        id
      end

    claims = for {id, claim} <- records, claim["implementation"] in @families, do: id
    assert Enum.sort(links) == Enum.sort(claims)

    refute Enum.any?(
             Design.fidelity_declarations(),
             &(&1["model"]["variant"] in ~w(equivalent_circuit_v1 electrical_solar_array_v1))
           )
  end

  test "serialized mission capabilities use assurance levels and agree with linked claims" do
    levels = ModelValidation.capabilities().validation_levels

    for model <- Registry.models() |> Map.values() |> Enum.uniq() do
      capability = model.capabilities() |> JSON.encode!() |> JSON.decode!()

      if level = capability["validation_level"] do
        assert level in levels
        assert capability["estimate"] == "first_order_analytic"
      end

      if id = capability["validation_record"] do
        assert {:ok, claim} = ModelValidation.record(id)
        assert capability["validation_level"] == claim["validation_level"]
        assert id == model.fidelity_declaration()["validation_record"]
      end
    end

    assert %{"validation_record" => id, "known_limits" => [_ | _]} = Illumination.capabilities()
    assert id == Illumination.fidelity_declaration()["validation_record"]
  end
end
