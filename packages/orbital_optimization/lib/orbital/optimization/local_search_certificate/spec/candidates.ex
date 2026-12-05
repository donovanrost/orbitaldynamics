defmodule Orbital.Optimization.LocalSearchCertificate.Spec.Candidates do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :id, :stable_id, required: true
  field :generation_index, :integer, required: true, min: 0

  field :parameters, :json_term,
    required: true,
    schema: %{
      "additionalProperties" => %{"type" => "number"},
      "minProperties" => 1,
      "propertyNames" => %{"pattern" => "^[A-Za-z][A-Za-z0-9_.-]*(?![\\s\\S])"},
      "type" => "object"
    }

  field :move, :json_term,
    required: true,
    schema: %{
      "oneOf" => [
        %{
          "additionalProperties" => false,
          "properties" => %{"type" => %{"const" => "seed", "type" => "string"}},
          "required" => ["type"],
          "type" => "object"
        },
        %{
          "additionalProperties" => false,
          "properties" => %{
            "delta" => %{"type" => "number"},
            "direction" => %{"enum" => ["decrease", "increase"], "type" => "string"},
            "from" => %{"type" => "number"},
            "parameter" => %{
              "pattern" => "^[A-Za-z][A-Za-z0-9_.-]*(?![\\s\\S])",
              "type" => "string"
            },
            "to" => %{"type" => "number"},
            "type" => %{"const" => "axis_step", "type" => "string"}
          },
          "required" => ["type", "parameter", "direction", "delta", "from", "to"],
          "type" => "object"
        }
      ]
    }
end
