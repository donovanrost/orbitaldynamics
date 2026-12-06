defmodule Orbital.Artifact.Spec.SemanticModeTest do
  use ExUnit.Case, async: true

  defmodule Row do
    use Orbital.Artifact.Spec, fragment: true

    field :id, :stable_id, required: true

    def semantic_checks(%{"id" => "bad"} = _row, path), do: [issue("#{path}.id", "row semantic")]
    def semantic_checks(_row, _path), do: []
  end

  defmodule Child do
    use Orbital.Artifact.Spec, contract: "sem_child.v1", family: "sem_child", version: 1

    field :n, :integer, required: true
  end

  defmodule Strict do
    use Orbital.Artifact.Spec, contract: "sem_strict.v1", family: "sem_strict", version: 1
    field :a, :integer, required: true
    field :row, nested(Row)
    field :child, contract("sem_child.v1"), required: false

    def semantic_checks(_artifact, path), do: [issue(path, "parent semantic")]
  end

  defmodule Tolerant do
    use Orbital.Artifact.Spec,
      contract: "sem_tolerant.v1",
      family: "sem_tolerant",
      version: 1,
      semantic_checks: :after_own_primitives

    field :a, :integer, required: true
    field :row, nested(Row)
    field :rows, list_of(nested(Row))

    def semantic_checks(_artifact, path), do: [issue(path, "parent semantic")]
  end

  defp messages(module, artifact),
    do: module.issues(artifact, "$") |> Enum.map(&{&1["path"], &1["message"]})

  test "default mode: nested issues suppress the parent's semantic checks" do
    assert [{"$.row.id", "must be a stable ID string"}] =
             messages(Strict, %{"a" => 1, "row" => %{"id" => 5}})

    assert [{"$.row.id", "row semantic"}] =
             messages(Strict, %{"a" => 1, "row" => %{"id" => "bad"}})
  end

  test "after_own_primitives: parent semantics run beside nested issues" do
    assert [{"$.row.id", "row semantic"}, {"$", "parent semantic"}] =
             messages(Tolerant, %{"a" => 1, "row" => %{"id" => "bad"}})

    assert [{"$.rows[0].id", _}, {"$", "parent semantic"}] =
             messages(Tolerant, %{"a" => 1, "rows" => [%{"id" => 3}]})
  end

  test "after_own_primitives: own primitive issues still suppress parent semantics" do
    assert [{"$.a", "must be an integer"}, {"$.row.id", _}] =
             messages(Tolerant, %{"a" => "x", "row" => %{"id" => 5}})

    assert [{"$.row", "must be a map"}] = messages(Tolerant, %{"a" => 1, "row" => 7})
  end

  test "the nested marker never leaks" do
    for issue <- Tolerant.issues(%{"a" => 1, "row" => %{"id" => 5}}, "$"),
        do: assert(Map.keys(issue) |> Enum.sort() == ["message", "path", "severity"])
  end

  test "a struct is reported once as not-a-map, not as undeclared keys" do
    assert [{"$.row", "must be a map"}] =
             messages(Strict, %{"a" => 1, "row" => %URI{scheme: "https"}})
  end
end
