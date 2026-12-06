defmodule Orbital.Governance.Policy.PolicyBundleSpecTest do
  use ExUnit.Case, async: true

  test "model_limits item enum is the policy known limits" do
    {:ok, _module, %{"spec_module" => module}} =
      Orbital.Artifact.Catalog.fetch("policy_bundle.v2")

    schema =
      Orbital.Artifact.Spec.JsonSchema.document(module.__spec__(),
        json_schema_draft: "https://json-schema.org/draft/2020-12/schema",
        id_base: "https://example.test/",
        title_prefix: "",
        compatibility_policy: %{"policy_version" => 1},
        identity_policy: %{"policy_version" => 1}
      )

    assert get_in(schema, ["properties", "model_limits", "items", "enum"]) ==
             Orbital.Governance.Policy.model_limits()
  end
end
