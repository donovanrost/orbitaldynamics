defmodule OrbitalDynamics.Artifact.Spec.EquivalenceTest do
  use ExUnit.Case, async: true

  alias OrbitalDynamics.Artifact.Spec.Equivalence

  defmodule Child do
    use OrbitalDynamics.Artifact.Spec, contract: "toy_child.v1", family: "toy_child", version: 1

    schema_contract_field required: :standalone
    field :id, :stable_id, required: true
    field :kind, enum(["a", "b"]), required: true
  end

  defmodule Catalog do
    def fetch("toy_child.v1"), do: {:ok, Child, Child.contracts()["toy_child.v1"]}
    def fetch(_name), do: :error
  end

  defmodule Parent do
    use OrbitalDynamics.Artifact.Spec,
      contract: "toy_parent.v1",
      family: "toy_parent",
      version: 1,
      catalog: Catalog

    schema_contract_field()
    field :child, contract("toy_child.v1"), required: true
    field :embedded, nested(Child)
    field :count, :integer, min: 0, required: true

    field :items, list_of(:object), required: true do
      field :n, :number, required: true
    end
  end

  # An "old" validator that only checks field presence, like a minimal hand-written contract.
  defp old_validator(artifact) do
    for key <- ["schema_contract", "child", "count", "items"], not Map.has_key?(artifact, key) do
      %{"severity" => "error", "path" => "$.#{key}", "message" => "is required"}
    end
  end

  defp base,
    do: %{
      "schema_contract" => "toy_parent.v1",
      "child" => %{"schema_contract" => "toy_child.v1", "id" => "c1", "kind" => "a"},
      "embedded" => %{"id" => "e1", "kind" => "b"},
      "count" => 2,
      "items" => [%{"n" => 1}]
    }

  test "contract fields validate through the catalog and re-root the path" do
    assert [] = Parent.issues(base())
    bad = put_in(base(), ["child", "kind"], "z")
    assert [%{"path" => "$.child.kind"}] = Parent.issues(bad)
  end

  test "required: :standalone is required at the root only" do
    assert [%{"path" => "$.schema_contract", "message" => "is required"}] =
             Child.issues(%{"id" => "c1", "kind" => "a"})

    assert [] = Parent.issues(base())
    assert Child.json_schema()["required"] == ["schema_contract", "id", "kind"]

    assert Parent.json_schema()["properties"]["embedded"]["required"] == ["id", "kind"]
  end

  test "corpus holds the base artifact and drop/type/enum mutations, recursing into nested objects" do
    labels = Parent |> Equivalence.corpus([base()]) |> Enum.map(&elem(&1, 0))
    assert "base:0" in labels
    assert "drop:$.count@0" in labels
    assert "type:$.count@0" in labels
    assert "range:$.count@0" in labels
    assert "drop:$.items[0].n@0" in labels
    assert "enum:$.embedded.kind@0" in labels
    assert "pattern:$.embedded.id@0" in labels
  end

  test "compare classifies differences" do
    corpus = Equivalence.corpus(Parent, [base()])
    old = Equivalence.outcomes(corpus, &old_validator/1)
    new = Equivalence.outcomes(corpus, &Parent.issues/1)

    report = Equivalence.compare(old, new)
    kinds = report.differences |> Enum.map(& &1.kind) |> Enum.uniq() |> Enum.sort()

    # The minimal old validator never checks types: the spec is stricter on every type/range/enum mutation.
    assert :new_stricter in kinds
    assert Enum.all?(report.differences, &(&1.kind in [:new_stricter, :path_mismatch]))
    assert report.unexpected != []

    allowed =
      Equivalence.compare(old, new, allow: [{:new_stricter, ~r/^(type|range|enum|pattern):/}])

    assert Enum.all?(
             allowed.unexpected,
             &(&1.kind != :new_stricter or String.starts_with?(&1.label, "drop:"))
           )

    # drop mutations agree: both validators reject a missing required field at the same path.
    assert Enum.all?(report.differences, &(not String.starts_with?(&1.label, "drop:$.count")))
  end

  test "outcomes of identical validators agree and snapshots round-trip" do
    corpus = Equivalence.corpus(Parent, [base()])
    path = Path.join(System.tmp_dir!(), "toy_snapshot_#{System.unique_integer([:positive])}.json")
    on_exit(fn -> File.rm(path) end)

    Equivalence.write_snapshot!(path, corpus, &Parent.issues/1)
    snapshot = Equivalence.read_snapshot!(path)
    report = Equivalence.compare(snapshot, Equivalence.outcomes(corpus, &Parent.issues/1))

    assert report.differences == []
    assert report.total == length(corpus)
  end

  test "schema_diff reports differences with paths and ignores key order" do
    expected = %{"a" => %{"b" => [1, 2], "c" => "x"}, "d" => 1}

    assert [] =
             Equivalence.schema_diff(expected, %{"d" => 1, "a" => %{"c" => "x", "b" => [1, 2]}})

    assert [
             %{path: ["a", "b", 1], expected: 2, actual: 3},
             %{path: ["d"], expected: 1, actual: :missing}
           ] =
             Equivalence.schema_diff(expected, %{"a" => %{"b" => [1, 3], "c" => "x"}})
  end

  test "find_artifacts walks decoded JSON files" do
    dir = Path.join(System.tmp_dir!(), "toy_artifacts_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    File.write!(Path.join(dir, "a.json"), JSON.encode!(%{"wrap" => [base()]}))

    assert [found] = Equivalence.find_artifacts(dir, &Equivalence.matches?(&1, Parent))
    assert found["count"] == 2
  end
end
