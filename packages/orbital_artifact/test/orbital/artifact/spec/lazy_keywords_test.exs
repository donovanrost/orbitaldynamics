defmodule Orbital.Artifact.Spec.LazyKeywordsTest do
  use ExUnit.Case, async: true

  defmodule Registry do
    @moduledoc false
    def keywords, do: %{"allOf" => [%{"if" => %{"properties" => %{"id" => %{"const" => "a"}}}}]}
  end

  defmodule Lazy do
    @moduledoc false
    use Orbital.Artifact.Spec,
      contract: "lazy.v1",
      family: "lazy",
      version: 1,
      schema_keywords: {Orbital.Artifact.Spec.LazyKeywordsTest.Registry, :keywords, []}

    schema_contract_field()
    field :id, :string, required: true
  end

  defmodule Static do
    @moduledoc false
    use Orbital.Artifact.Spec,
      contract: "static.v1",
      family: "static",
      version: 1,
      schema_keywords: [{"minProperties", 1}]

    schema_contract_field()
  end

  test "a {module, function, args} keyword source is evaluated when the schema is built" do
    assert %{"allOf" => [%{"if" => _}], "type" => "object"} = Lazy.json_schema()
  end

  test "static keywords stay compile-time data" do
    assert %{"minProperties" => 1} = Static.json_schema()
  end
end
