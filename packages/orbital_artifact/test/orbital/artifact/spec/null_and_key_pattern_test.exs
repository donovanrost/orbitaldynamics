defmodule Orbital.Artifact.Spec.NullAndKeyPatternTest do
  use ExUnit.Case, async: true

  test "loose string and key anchors are rejected at definition time" do
    for field <- [
          ~s|field :value, :string, pattern: "Z$"|,
          ~s|field :items, map_of(:string), key_pattern: "x$"|
        ] do
      assert_raise ArgumentError, ~r/loose/, fn ->
        Code.compile_string("""
        defmodule InvalidAnchor do
          use Orbital.Artifact.Spec, fragment: true
          #{field}
        end
        """)
      end
    end
  end

  defmodule Identity do
    use Orbital.Artifact.Spec, fragment: true, closed: true

    field :algorithm, :string, required: true, const: "sha"
    field :digest, :string, required: true, pattern: "^[0-9a-f]{4}(?![\\s\\S])"
  end

  defmodule Sample do
    use Orbital.Artifact.Spec, contract: "nk.v1", family: "nk", version: 1

    field :identity, one_of([:null, nested(Identity)]), required: true

    field :entries, map_of(:object), required: true, key_pattern: "^[a-z]+(?![\\s\\S])" do
      field :id, :stable_id, required: true
    end
  end

  defp messages(artifact),
    do: Sample.issues(artifact, "$") |> Enum.map(&{&1["path"], &1["message"]})

  @ok %{"identity" => nil, "entries" => %{"abc" => %{"id" => "x1"}}}

  test "a :null alternative accepts null (nil or :null) and the declared object" do
    assert [] = messages(@ok)
    assert [] = messages(%{@ok | "identity" => :null})
    assert [] = messages(%{@ok | "identity" => %{"algorithm" => "sha", "digest" => "00ff"}})
  end

  test "a one_of with :null rejects anything else" do
    assert [{"$.identity", "must match one of the declared alternatives"}] =
             messages(%{@ok | "identity" => %{"algorithm" => "sha", "digest" => "xyz"}})

    assert [{"$.identity", "must match one of the declared alternatives"}] =
             messages(%{@ok | "identity" => 3})
  end

  test "key_pattern is enforced on map_of keys and exported as propertyNames" do
    assert [{"$.entries.ABC", "key must match pattern ^[a-z]+(?![\\s\\S])"}] =
             messages(%{@ok | "entries" => %{"ABC" => %{"id" => "x1"}}})

    assert %{"propertyNames" => %{"pattern" => "^[a-z]+(?![\\s\\S])"}} =
             Sample.json_schema()["properties"]["entries"]
  end

  test "the :null alternative is exported as a null type" do
    assert %{"oneOf" => [%{"type" => "null"}, %{"type" => "object"}]} =
             Sample.json_schema()["properties"]["identity"]
  end
end
