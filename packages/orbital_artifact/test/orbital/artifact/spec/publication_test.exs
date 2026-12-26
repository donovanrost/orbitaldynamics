defmodule Orbital.Artifact.Spec.PublicationTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Spec.Publication

  defmodule Child do
    use Orbital.Artifact.Spec, contract: "child.v1", family: "child", version: 1
    field :id, :string, required: :standalone
    field :status, enum(["ready"]), required: true, nullable: true
  end

  defmodule Parent do
    use Orbital.Artifact.Spec, contract: "parent.v1", family: "parent", version: 1, revision: 2
    field :child, contract("child.v1"), nullable: true, schema: %{"description" => "One child"}
    field :nested, list_of(nested(Child))
    field :other, :map
  end

  defmodule Override do
    use Orbital.Artifact.Spec, fragment: true
    field :child, nested(Child), schema: %{"required" => []}
  end

  test "structural overrides cannot silently intersect a referenced schema" do
    assert_raise ArgumentError, ~r/structural override.*required/, fn ->
      Publication.document(Override.__spec__(), %{}, %{})
    end
  end

  test "contract references use root constraints and fragments use embedded constraints" do
    assert Parent.__spec__().revision == 2
    doc = Publication.document(Parent.__spec__(), Child.contracts(), %{})

    assert doc["properties"]["child"] == %{
             "description" => "One child",
             "anyOf" => [%{"$ref" => "#/$defs/child.v1"}, %{"type" => "null"}]
           }

    assert doc["properties"]["other"] == %{"type" => "object"}
    assert doc["$defs"]["child.v1"]["required"] == ["id", "status"]
    assert doc["$defs"]["child.v1"]["properties"]["status"]["enum"] == ["ready", :null]
    assert "#/$defs/" <> name = doc["properties"]["nested"]["items"]["$ref"]
    assert doc["$defs"][name]["required"] == ["status"]
    assert map_size(doc["$defs"]) == 2
  end

  test "only schema positions are compacted, leaving literal instance data untouched" do
    row = %{"properties" => Map.new(~w(a b c), &{&1, %{"type" => "number"}})}
    doc = Publication.compact(%{"properties" => %{"x" => row, "y" => row}, "const" => row})
    assert doc["const"] == row
    assert doc["properties"]["x"] == doc["properties"]["y"]
    assert "#/$defs/" <> name = doc["properties"]["x"]["$ref"]
    assert doc["$defs"][name] == row
  end
end
