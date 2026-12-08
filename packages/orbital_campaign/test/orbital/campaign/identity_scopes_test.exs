defmodule Orbital.Campaign.IdentityScopesTest do
  use ExUnit.Case, async: true

  alias Orbital.Artifact.{ExportPolicy, JsonExport}
  alias Orbital.Campaign.IdentityScopes

  test "the campaign scopes are registered with the artifact export policy" do
    assert ExportPolicy.generated_id_scopes() == IdentityScopes.all()
    assert IdentityScopes.all() != []
  end

  test "the generic JSON Schema export publishes the registered scopes" do
    {:ok, schema} = JsonExport.json_schema("campaign_plan.v2")

    assert get_in(schema, ["x-orbital-dynamics", "identity_policy", "generated_id_scopes"]) ==
             IdentityScopes.all()
  end
end
