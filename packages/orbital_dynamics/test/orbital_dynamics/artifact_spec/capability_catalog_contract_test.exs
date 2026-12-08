defmodule OrbitalDynamics.ArtifactSpec.CapabilityCatalogContractTest do
  @moduledoc """
  `capability_catalog.v1` spec. The base artifact is the live catalogue, because the contract
  ties `validation.schema.artifact_contracts` to the contracts registered right now.
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations
  alias Orbital.Artifact.CapabilityCatalogSpec

  @name "capability_catalog.v1"

  defp catalog,
    do:
      OrbitalDynamics.capability_catalog_artifact()
      |> Orbital.Artifact.Encoding.stringify_keys()
      |> JSON.encode!()
      |> JSON.decode!()

  test "the live capability catalogue validates through the catalogue" do
    assert_valid_artifact(catalog(), contract: @name)
  end

  test "a catalogue that disagrees with the registry is invalid" do
    catalog = catalog()
    names = get_in(catalog, ["validation", "schema", "artifact_contracts"])
    broken = put_in(catalog, ["validation", "schema", "artifact_contracts"], tl(names))
    refute valid_artifact?(broken, contract: @name)
  end

  test "every single-field breakage of the live catalogue is rejected" do
    result = Mutations.check(CapabilityCatalogSpec, catalog())
    assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
    assert result.total > 20
  end
end
