defmodule Orbital.Assurance.ModelValidation.Provider do
  @moduledoc """
  How a package contributes model-validation records.

  A package that owns numerical models implements this behaviour and lists the
  module under its own `:model_validation_providers` application environment
  key (in `mix.exs`, `application: [env: [model_validation_providers: [Mod]]]`).
  `Orbital.Assurance.ModelValidation.Registry` reads that key from every loaded
  application, so this package never depends on the packages that register.

    * `records/0` - the validation records the package owns, each a map with a
      unique `"id"`;
    * `implementation_ids/0` (optional) - implementation module => record id,
      used to look a record up by module and to attach records to result sets;
    * `output_ids/0` (optional) - result-set output name (atom or string) => record id.
  """

  @callback records() :: [map()]
  @callback implementation_ids() :: %{module() => String.t()}
  @callback output_ids() :: %{(atom() | String.t()) => String.t()}

  @doc "Project a trajectory into canonical validation parameters for a base record."
  @callback validation_parameters(String.t(), term()) :: {:ok, map()} | {:error, atom()}

  @optional_callbacks implementation_ids: 0, output_ids: 0, validation_parameters: 2
end
