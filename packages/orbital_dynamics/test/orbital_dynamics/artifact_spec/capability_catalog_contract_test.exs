defmodule OrbitalDynamics.ArtifactSpec.CapabilityCatalogContractTest do
  @moduledoc """
  `capability_catalog.v1` spec against the recorded outcomes of the hand-written validator it
  replaced (C5a). The base artifact is the live catalogue, because the contract ties
  `validation.schema.artifact_contracts` to the contracts registered right now.
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Equivalence
  alias OrbitalDynamics.Validation.CapabilityCatalogSpec

  @name "capability_catalog.v1"
  @fixtures Path.expand("../../fixtures/equivalence", __DIR__)
  @allow [{:new_stricter, ~r/^(?!base:)/}]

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

  test "validator agrees with the recorded old validator" do
    corpus = Equivalence.corpus(CapabilityCatalogSpec, [catalog()])
    new = Equivalence.outcomes(corpus, Equivalence.contract_issues(CapabilityCatalogSpec, @name))
    old = @fixtures |> Path.join("#{@name}.json") |> Equivalence.read_snapshot!()
    report = Equivalence.compare(old, new, allow: @allow)

    assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)
    assert new["base:0"]["accept"] and old["base:0"]["accept"]
  end
end
