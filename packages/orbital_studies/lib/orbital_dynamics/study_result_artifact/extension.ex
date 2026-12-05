defmodule OrbitalDynamics.StudyResultArtifact.Extension do
  @moduledoc """
  Sections and contract validation that other packages add to a study result
  artifact.

  The result artifact owns trajectories, events, the execution report and
  rankings. Sections that depend on higher layers (a campaign plan, a candidate
  refresh, constraint results) and validation against the full contract catalogue
  come from extension modules implementing this behaviour. Packages list them
  under the `:study_result_artifact_extensions` application environment key;
  every loaded application is read.

  Contribution runs in two stages so an extension can see what earlier ones
  produced: `:primary` right after the base artifact is built, and `:evaluation`
  after the execution report and rankings exist (constraint results are
  evaluated against the artifact as it stands then).
  """

  @type stage :: :primary | :evaluation

  @doc "Returns the artifact with this extension's sections added for `stage`."
  @callback contribute(
              stage(),
              artifact :: map(),
              OrbitalDynamics.ResultSet.t(),
              opts :: keyword()
            ) ::
              map()

  @doc "Validates an artifact against the contract named by `opts`."
  @callback validate_artifact(artifact :: term(), opts :: keyword()) ::
              {:ok, map()} | {:error, map()}

  @optional_callbacks contribute: 4, validate_artifact: 2

  @env_key :study_result_artifact_extensions

  @doc "Every registered extension module, in application-name order."
  @spec all() :: [module()]
  def all do
    Application.loaded_applications()
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
    |> Enum.flat_map(&Application.get_env(&1, @env_key, []))
  end

  @doc "Applies every extension's contribution for `stage`."
  @spec contribute(map(), stage(), OrbitalDynamics.ResultSet.t(), keyword()) :: map()
  def contribute(artifact, stage, result_set, opts) do
    all()
    |> Enum.filter(&exports?(&1, :contribute, 4))
    |> Enum.reduce(artifact, & &1.contribute(stage, &2, result_set, opts))
  end

  @doc """
  Validates an artifact with the first extension that provides validation.

  Raises when no extension does: result artifacts are validated against the
  contract catalogue, which a registering package must supply.
  """
  @spec validate_artifact(term(), keyword()) :: {:ok, map()} | {:error, map()}
  def validate_artifact(artifact, opts) do
    case Enum.find(all(), &exports?(&1, :validate_artifact, 2)) do
      nil -> raise "no #{inspect(@env_key)} extension provides validate_artifact/2"
      extension -> extension.validate_artifact(artifact, opts)
    end
  end

  defp exports?(module, function, arity) do
    Code.ensure_loaded?(module) and function_exported?(module, function, arity)
  end
end
