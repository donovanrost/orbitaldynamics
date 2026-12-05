defmodule Orbital.Artifact.SpecTest do
  use ExUnit.Case, async: true

  defmodule Vocab do
    def statuses, do: %{ok: [:green, :red]}
  end

  defmodule Row do
    use Orbital.Artifact.Spec, fragment: true

    field :id, :stable_id, required: true
    field :value, :number, required: true, min: 0.0, max: 1.0
  end

  defmodule Report do
    use Orbital.Artifact.Spec,
      contract: "toy_report.v1",
      family: "toy_report",
      version: 1

    schema_contract_field()
    schema_version_field()
    field :status, enum({Vocab, :statuses, [], :ok}), required: true
    field :count, :integer, min: 0
    field :big, :integer
    field :point, vector(3)
    field :source, one_of([:string, :map])
    field :counts, map_of(integer(min: 0), keys: ["a", "b"])
    field :rows, list_of(nested(Row)), required: true

    field :epoch, :object, required: true do
      field :seconds, :number, required: true
      field :scale, :string, required: true
    end

    field :tags, list_of(:object) do
      field :name, :string, required: true
    end

    model_limits {__MODULE__, :limits, []}

    def limits, do: [:a, :b]

    def semantic_checks(%{"rows" => rows}, path) do
      if length(rows) > 2, do: [issue("#{path}.rows", "must hold at most two rows")], else: []
    end
  end

  defp valid do
    %{
      "schema_contract" => "toy_report.v1",
      "schema_version" => 1,
      "status" => "green",
      "rows" => [%{"id" => "r1", "value" => 0.5}],
      "epoch" => %{"seconds" => 1.0, "scale" => "utc"},
      "model_limits" => ["a", "b"]
    }
  end

  defp paths(artifact), do: Report.issues(artifact, "$") |> Enum.map(&{&1["path"], &1["message"]})

  test "accepts a valid artifact and reports through the Contract behaviour" do
    assert {:ok, %{"status" => "pass", "schema_contract" => "toy_report.v1"}} =
             Report.validate(valid())

    assert %{"toy_report.v1" => %{"required_fields" => required}} = Report.contracts()
    assert "rows" in required and "status" in required
  end

  test "missing and mistyped fields" do
    assert [{"$.status", "is required"}] = paths(Map.delete(valid(), "status"))

    assert [{"$.status", "must be one of [\"green\", \"red\"]"}] =
             paths(%{valid() | "status" => "blue"})

    assert [{"$.count", "must be a non-negative integer"}] = paths(Map.put(valid(), "count", -1))
    assert [{"$.count", "must be a non-negative integer"}] = paths(Map.put(valid(), "count", "x"))
    assert [{"$.big", "must be an integer"}] = paths(Map.put(valid(), "big", "x"))

    assert [{"$.point", "must be a three-element number array"}] =
             paths(Map.put(valid(), "point", [1]))

    assert [{"$.source", _}] = paths(Map.put(valid(), "source", 3))
    assert [{"$.counts.c", _}] = paths(Map.put(valid(), "counts", %{"c" => 1}))

    assert [{"$.rows[0].value", "must be between 0.0 and 1.0"}] =
             paths(%{valid() | "rows" => [%{"id" => "r1", "value" => 2}]})

    assert [{"$.rows[0]", "must be an object"}] = paths(%{valid() | "rows" => [1]})
    assert [{"$.epoch.scale", "is required"}] = paths(%{valid() | "epoch" => %{"seconds" => 1}})
    assert [{"$.tags[0].name", "is required"}] = paths(Map.put(valid(), "tags", [%{}]))
    assert [{"$.model_limits", _}] = paths(%{valid() | "model_limits" => ["a"]})
  end

  test "a vector rejects an improper list instead of raising" do
    assert [{"$.point", "must be a three-element number array"}] =
             paths(Map.put(valid(), "point", [1, 2 | 3]))
  end

  test "optional fields accept null; semantic checks run after primitives pass" do
    assert [] = paths(Map.put(valid(), "count", :null))
    rows = for i <- 1..3, do: %{"id" => "r#{i}", "value" => 0.1}
    assert [{"$.rows", "must hold at most two rows"}] = paths(%{valid() | "rows" => rows})
    assert [{"$.status", _}] = paths(%{valid() | "rows" => rows, "status" => "blue"})
  end

  test "derived JSON schema" do
    schema = Report.json_schema()
    assert schema["required"] == ["schema_contract", "schema_version", "status", "rows", "epoch"]
    assert schema["properties"]["status"] == %{"type" => "string", "enum" => ["green", "red"]}

    assert schema["properties"]["rows"]["items"]["properties"]["value"] ==
             %{"type" => "number", "minimum" => 0.0, "maximum" => 1.0}

    assert schema["properties"]["model_limits"]["const"] == ["a", "b"]
    assert schema["properties"]["counts"]["propertyNames"] == %{"enum" => ["a", "b"]}

    doc =
      Report.json_document(
        json_schema_draft: "d",
        id_base: "https://x/",
        title_prefix: "T ",
        compatibility_policy: %{"policy_version" => 1},
        identity_policy: %{"policy_version" => 2}
      )

    assert doc["$id"] == "https://x/toy_report.v1.schema.json"
    assert doc["x-orbital-dynamics"]["identity_policy_version"] == 2
  end
end
