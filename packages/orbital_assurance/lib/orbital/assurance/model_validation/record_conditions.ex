defmodule Orbital.Assurance.ModelValidation.RecordConditions do
  @moduledoc """
  Schema conditions pin the registered claim, including exact sample coverage.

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
    |> Enum.map(fn %{"id" => id} = record ->
      properties =
        Map.new(fields(), fn field ->
          case Map.fetch(record, field) do
            {:ok, value} -> {field, %{"const" => value}}
            :error -> {field, false}
          end
        end)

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
          "properties" => properties,
          "required" => Map.keys(Map.take(record, fields())) |> Enum.sort()
        }
      }
    end)
  end

  def fields,
    do:
      ~w(model implementation known_limits input_roles datasets validation_level covered_regime tolerances scope refines)
end
