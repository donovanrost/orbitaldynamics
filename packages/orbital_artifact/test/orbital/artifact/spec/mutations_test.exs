defmodule Orbital.Artifact.Spec.MutationsTest do
  use ExUnit.Case, async: true

  alias Orbital.Artifact.Spec.Mutations

  defmodule Child do
    use Orbital.Artifact.Spec, contract: "toy_child.v1", family: "toy_child", version: 1

    schema_contract_field required: :standalone
    field :id, :stable_id, required: true
    field :kind, enum(["a", "b"]), required: true
  end

  defmodule Catalog do
    def fetch("toy_child.v1"), do: {:ok, Child, Child.contracts()["toy_child.v1"]}
    def fetch(_name), do: :error
  end

  defmodule Parent do
    use Orbital.Artifact.Spec,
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

  defp base,
    do: %{
      "schema_contract" => "toy_parent.v1",
      "child" => %{"schema_contract" => "toy_child.v1", "id" => "c1", "kind" => "a"},
      "embedded" => %{"id" => "e1", "kind" => "b"},
      "count" => 2,
      "items" => [%{"n" => 1}, %{"n" => 2}]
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

  test "mutations cover drop, type, enum, pattern and range, recursing into nested objects" do
    labels =
      Parent |> Mutations.mutations(base()) |> Enum.map(&"#{&1.kind}:#{&1.path}")

    for expected <- [
          "drop:$.count",
          "type:$.count",
          "range:$.count",
          "drop:$.items[0].n",
          "enum:$.embedded.kind",
          "pattern:$.embedded.id"
        ] do
      assert expected in labels
    end
  end

  test "prune keeps the first element of declared lists of objects and leaves scalar lists and constants whole" do
    pruned =
      Mutations.prune(Parent, put_in(base(), ["items"], [%{"n" => 1}, %{"n" => 2}, %{"n" => 3}]))

    assert pruned["items"] == [%{"n" => 1}]
    assert Mutations.prune(Parent, base()) == Map.put(base(), "items", [%{"n" => 1}])
  end

  test "a list the spec pins to a constant is neither pruned nor mutated below its field" do
    defmodule Pinned do
      use Orbital.Artifact.Spec, contract: "toy_pinned.v1", family: "toy_pinned", version: 1

      schema_contract_field()

      field :rows, list_of(:object), const: [%{"n" => 1}, %{"n" => 2}] do
        field :n, :number, required: true
      end
    end

    artifact = %{"schema_contract" => "toy_pinned.v1", "rows" => [%{"n" => 1}, %{"n" => 2}]}
    assert Mutations.prune(Pinned, artifact) == artifact

    paths = Pinned |> Mutations.mutations(artifact) |> Enum.map(& &1.path) |> Enum.uniq()
    assert "$.rows" in paths
    refute Enum.any?(paths, &String.starts_with?(&1, "$.rows["))

    assert %{base: :pruned, survivors: []} = Mutations.check(Pinned, artifact)
  end

  test "a pruned artifact that fails a cross-check is mutated against its baseline errors" do
    defmodule Counted do
      def __spec__, do: Parent.__spec__()

      def issues(artifact, path) do
        count_errors =
          if is_list(artifact["items"]) and artifact["count"] == length(artifact["items"]),
            do: [],
            else: [%{"severity" => "error", "path" => "$.count", "message" => "must equal items"}]

        Parent.issues(artifact, path) ++ count_errors
      end
    end

    # count 2 matches the two items; the pruned artifact (one item) breaks the cross-check
    result = Mutations.check(Counted, base())
    assert %{base: :pruned_baseline, survivors: []} = result
    assert result.total > 8
  end

  test "a conforming spec has no survivors and is checked on the pruned artifact" do
    result = Mutations.check(Parent, base())
    assert %{base: :pruned, survivors: [], allowed: []} = result
    assert result.total > 8
  end

  test "an artifact the spec rejects yields no mutations" do
    assert %{base: :none, total: 0} = Mutations.check(Parent, Map.delete(base(), "count"))
  end

  test "survivors are reported, and :allow moves documented ones aside" do
    # A spec that only checks presence: the mutations of type, range and enum survive.
    defmodule Lax do
      def __spec__, do: Parent.__spec__()

      def issues(artifact, _path) do
        for key <- ["child", "count", "items"], not Map.has_key?(artifact, key) do
          %{"severity" => "error", "path" => "$.#{key}", "message" => "is required"}
        end
      end
    end

    result = Mutations.check(Lax, base())
    assert Enum.any?(result.survivors, &(&1.label == "type:$.count"))
    refute Enum.any?(result.survivors, &(&1.label == "drop:$.count"))

    allowed = Mutations.check(Lax, base(), allow: [{"type", ~r/\$\.count$/}])
    assert Enum.any?(allowed.allowed, &(&1.label == "type:$.count"))
    refute Enum.any?(allowed.survivors, &(&1.label == "type:$.count"))
  end

  test "find_artifacts walks decoded JSON files" do
    dir = Path.join(System.tmp_dir!(), "toy_artifacts_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    File.write!(Path.join(dir, "a.json"), JSON.encode!(%{"wrap" => [base()]}))

    assert [found] = Mutations.find_artifacts(dir, &Mutations.matches?(&1, Parent))
    assert found["count"] == 2
  end
end
