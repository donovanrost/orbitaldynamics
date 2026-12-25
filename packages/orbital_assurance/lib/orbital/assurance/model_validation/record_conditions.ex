defmodule Orbital.Assurance.ModelValidation.RecordConditions do
  @moduledoc """
  JSON Schema conditions that pin each registered validation record's `model` and
  `known_limits` to the registry value for its `id`.

  The registry is filled at runtime by the model-validation providers of the loaded
  packages, so `Orbital.Assurance.ModelValidation.RecordSpec` asks for these keywords each
  time its schema is built (a lazy `schema_keywords` of the spec).
  """

  alias Orbital.Artifact.StableIdValidation
  alias Orbital.Assurance.ModelValidation

  @doc "The `allOf` keyword for the registered records, or `%{}` when none are registered."
  @spec keywords() :: map()
  def keywords do
    case conditions() do
      [] -> %{}
      conditions -> %{"allOf" => conditions}
    end
  end

  @doc "One `if/then` condition per registered record, sorted by id."
  @spec conditions() :: [map()]
  def conditions do
    ModelValidation.registry()
    |> Map.values()
    |> Enum.sort_by(& &1["id"])
    |> Enum.map(fn %{
                     "id" => id,
                     "model" => model,
                     "known_limits" => limits,
                     "datasets" => datasets
                   } ->
      %{
        "if" => %{
          "properties" => %{
            "id" => %{
              "type" => "string",
              "pattern" => StableIdValidation.pattern(),
              "const" => id
            }
          }
        },
        "then" => %{
          "properties" => %{
            "model" => %{"const" => model},
            "known_limits" => %{"const" => limits},
            "datasets" => %{"const" => datasets}
          }
        }
      }
    end)
  end
end
