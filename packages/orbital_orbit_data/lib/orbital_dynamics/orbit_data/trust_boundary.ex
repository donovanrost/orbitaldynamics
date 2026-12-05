defmodule OrbitalDynamics.OrbitData.TrustBoundary do
  @moduledoc false

  # Shared by the accepted-state row specs: a row must declare its trust boundary
  # directly or under `provenance`.

  alias OrbitalDynamics.Artifact.Spec

  @doc "The JSON Schema `anyOf` stating the row-level trust boundary requirement."
  def schema_any_of do
    [
      %{"required" => ["trust_boundary"]},
      %{
        "required" => ["provenance"],
        "properties" => %{
          "provenance" => %{
            "type" => "object",
            "required" => ["trust_boundary"],
            "properties" => %{"trust_boundary" => %{"type" => "string"}},
            "additionalProperties" => true
          }
        }
      }
    ]
  end

  @doc "Issues for a row that declares no trust boundary."
  def row_issues(row, path, contract_name) do
    trust_boundary = Map.get(row, "trust_boundary")
    provenance_trust_boundary = get_in(row, ["provenance", "trust_boundary"])

    if present?(trust_boundary) or present?(provenance_trust_boundary),
      do: [],
      else: [
        Spec.issue(
          path <> ".trust_boundary",
          "#{contract_name} requires trust_boundary or provenance.trust_boundary"
        )
      ]
  end

  def present?(value), do: is_binary(value) and value != ""
end
