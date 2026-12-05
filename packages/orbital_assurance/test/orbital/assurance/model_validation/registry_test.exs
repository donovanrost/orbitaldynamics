defmodule Orbital.Assurance.ModelValidation.RegistryTest do
  use ExUnit.Case, async: false

  alias Orbital.Assurance.ModelValidation
  alias Orbital.Assurance.ModelValidation.Registry

  defmodule FakeProvider do
    @behaviour Orbital.Assurance.ModelValidation.Provider

    @impl true
    def records, do: [%{"id" => "fake.model"}]
  end

  test "owns no records without registered providers" do
    assert Registry.all() == %{}
    assert Registry.output_ids() == %{}
    assert Registry.fetch("fake.model") == :error
  end

  test "reads providers from every loaded application's environment" do
    Application.put_env(:orbital_assurance, :model_validation_providers, [FakeProvider])
    on_exit(fn -> Application.delete_env(:orbital_assurance, :model_validation_providers) end)

    assert {:ok, %{"id" => "fake.model"}} = Registry.fetch("fake.model")
    assert ModelValidation.registry() |> Map.keys() == ["fake.model"]
  end

  test "vocabulary and tolerance policy are package-local" do
    assert ModelValidation.vocabulary().model_acceptance_schema_contract ==
             "model_acceptance_report.v1"

    assert is_map(ModelValidation.tolerance_policy())
  end
end
