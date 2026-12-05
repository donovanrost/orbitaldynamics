defmodule OrbitalDynamics.Artifact.TestHelpers do
  @moduledoc """
  Validate artifacts in any package's tests through the runtime catalogue resolver.

  Lives in `lib` (no ExUnit dependency; failures raise `InvalidArtifact`) so every
  package that depends on `orbital_artifact` can use it:

      import OrbitalDynamics.Artifact.TestHelpers

      test "report is valid" do
        assert_valid_artifact(report)
      end

  Contracts resolve through `OrbitalDynamics.Artifact.Catalog`, so a test sees
  its own package's catalogue plus every catalogue of the packages below it.
  """

  alias OrbitalDynamics.Artifact.Catalog

  defmodule InvalidArtifact do
    defexception [:message, :report]
  end

  @doc "Validation result, `{:ok, report} | {:error, report}`. Does not raise."
  @spec validate_artifact(term(), keyword()) :: {:ok, map()} | {:error, map()}
  def validate_artifact(artifact, opts \\ []), do: Catalog.validate(artifact, opts)

  @doc "True when the artifact validates."
  @spec valid_artifact?(term(), keyword()) :: boolean()
  def valid_artifact?(artifact, opts \\ []),
    do: match?({:ok, _report}, validate_artifact(artifact, opts))

  @doc "Raises `InvalidArtifact` listing the errors unless the artifact validates; returns the report."
  @spec assert_valid_artifact(term(), keyword()) :: map()
  def assert_valid_artifact(artifact, opts \\ []) do
    case validate_artifact(artifact, opts) do
      {:ok, report} ->
        report

      {:error, report} ->
        errors = Enum.map_join(report["errors"], "\n", &"  #{&1["path"]}: #{&1["message"]}")

        raise InvalidArtifact,
          message: "artifact is not valid #{inspect(report["schema_contract"])}:\n#{errors}",
          report: report
    end
  end
end
