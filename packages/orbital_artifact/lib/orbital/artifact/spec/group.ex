defmodule Orbital.Artifact.Spec.Group do
  @moduledoc """
  Publishes several spec modules as one `Orbital.Artifact.Contract` module.

  Use it when a producer validates several related contracts through a single contract
  module (for example an artifact and its row contracts):

      defmodule MyApp.ReportContract do
        use Orbital.Artifact.Spec.Group, specs: [MyApp.Report, MyApp.ReportRow]
      end
  """

  defmacro __using__(opts) do
    specs = Keyword.fetch!(opts, :specs)

    quote do
      @behaviour Orbital.Artifact.Contract
      @group_specs unquote(specs)

      @impl Orbital.Artifact.Contract
      def contracts, do: Enum.reduce(@group_specs, %{}, &Map.merge(&2, &1.contracts()))

      @impl Orbital.Artifact.Contract
      def validate_contract(name, contract, artifact) do
        %{"spec_module" => module} = contract
        module.validate_contract(name, contract, artifact)
      end
    end
  end
end
