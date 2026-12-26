defmodule Orbital.Artifact.Spec.IndexTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Spec.Validator

  defmodule Sparse do
    use Orbital.Artifact.Spec, contract: "sparse.v1", family: "sparse", version: 1, closed: true
    field :z, :integer, required: true
    field :optional, :string
    field :a, :boolean, required: :standalone
    field :values, list_of(:number)
  end

  test "compiled and inline validation agree on sparse objects and diagnostic order" do
    compiled = Sparse.__spec__()
    inline = %{compiled | field_index: nil, checked_fields: nil}
    assert is_map(compiled.field_index)
    projected = %{compiled | module: nil, fields: []}
    assert [] = Validator.issues(projected, %{})
    assert [%{"path" => "$.z"}] = Validator.issues(projected, %{"z" => 1})

    for row <- [
          %{},
          %{"z" => 1, "a" => false},
          %{"z" => 1, "a" => false, "optional" => nil},
          %{
            "extra" => false,
            "a" => "bad",
            "optional" => 0,
            "values" => ["bad", 1, nil],
            "b" => 0
          }
        ] do
      assert Validator.issues(compiled, row) == Validator.issues(inline, row)
    end

    errors = Sparse.issues(%{"b" => 0, "a" => "bad", "optional" => 1, "extra" => false})
    assert Enum.map(errors, & &1["path"]) == ~w($.z $.optional $.a $.b $.extra)
  end
end
