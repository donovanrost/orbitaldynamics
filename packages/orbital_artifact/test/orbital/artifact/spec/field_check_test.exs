defmodule Orbital.Artifact.Spec.FieldCheckTest do
  use ExUnit.Case, async: true

  defmodule Checks do
    @moduledoc false
    alias Orbital.Artifact.Spec

    def odd(issues, _path, nil), do: issues
    def odd(issues, _path, n) when rem(n, 2) == 1, do: issues
    def odd(issues, path, _n), do: [Spec.issue(path, "must be odd") | issues]

    def below(issues, _path, value, limit) when value < limit, do: issues

    def below(issues, path, _value, limit),
      do: [Spec.issue(path, "must be below #{limit}") | issues]
  end

  defmodule Checked do
    use Orbital.Artifact.Spec, contract: "fc.v1", family: "fc", version: 1

    field :n, :integer, check: {Checks, :odd}
    field :m, :integer, check: {Checks, :below, [10]}
    field :plain, :integer
    field :flag, :json_term, const: false

    def semantic_checks(_artifact, path), do: [issue(path, "own semantic")]
  end

  defp messages(artifact),
    do: Checked.issues(artifact, "$") |> Enum.map(&{&1["path"], &1["message"]})

  test "field checks run after semantic_checks/2 with path, value and extra args" do
    assert [{"$", "own semantic"}, {"$.n", "must be odd"}, {"$.m", "must be below 10"}] =
             messages(%{"n" => 2, "m" => 11})
  end

  test "an absent optional field reaches its check as nil" do
    assert [{"$", "own semantic"}] = messages(%{"n" => 3, "m" => 1})
    assert [{"$", "own semantic"}] = messages(%{"m" => 1})
  end

  test "field checks wait for the primitive checks and do not change the schema" do
    assert [{"$.n", "must be an integer"}] = messages(%{"n" => "x", "m" => 1})
    refute inspect(Checked.json_schema()) =~ "check"
  end

  test "a json_term constant is enforced and exported" do
    assert [{"$.flag", "must equal false"}] =
             messages(%{"flag" => true})

    assert %{"const" => false} = Checked.json_schema()["properties"]["flag"]
  end
end
