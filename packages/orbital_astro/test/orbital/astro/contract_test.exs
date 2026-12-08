defmodule Orbital.Astro.ContractTest do
  @moduledoc """
  Contract tests of the astro specs: real artifacts validate through the catalogue, and
  every single-field breakage of a real artifact is rejected (`Orbital.Artifact.Spec.Mutations`).
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations

  @artifacts Path.expand("../../fixtures/base_artifacts", __DIR__)

  for {name, spec} <- [
        {"backend_acceptance_policy.v1", Orbital.Astro.Propagators.BackendAcceptancePolicySpec},
        {"environment_model_capability.v1", Orbital.Astro.Environment.ModelCapabilitySpec},
        {"environment_provider_capability.v1", Orbital.Astro.Environment.ProviderCapabilitySpec}
      ] do
    defp artifacts(unquote(name)),
      do: @artifacts |> Path.join("#{unquote(name)}.json") |> File.read!() |> JSON.decode!()

    test "#{name}: the catalogue resolves the spec and accepts the valid real artifacts" do
      name = unquote(name)
      assert {:ok, unquote(spec), _contract} = Orbital.Artifact.Catalog.fetch(name)

      valid = Enum.filter(artifacts(name), &(unquote(spec).issues(&1, "$") == []))
      assert valid != []
      for artifact <- valid, do: assert_valid_artifact(artifact, contract: name)
    end

    test "#{name}: every single-field breakage of a real artifact is rejected" do
      result = Mutations.check(unquote(spec), artifacts(unquote(name)))
      assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
      assert result.base != :none
      assert result.total > 0
    end
  end
end
