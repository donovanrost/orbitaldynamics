defmodule Orbital.Artifact.CatalogEmbeddedTest do
  use ExUnit.Case, async: true

  alias Orbital.Artifact.Catalog

  test "an unregistered contract adds no issues" do
    issues = [%{"severity" => "error", "path" => "$.a", "message" => "m"}]
    assert Catalog.validate_embedded(issues, "$.x", "no_such_contract.v1", %{}) == issues
  end
end
