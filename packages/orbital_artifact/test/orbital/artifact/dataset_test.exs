defmodule Orbital.Artifact.DatasetTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Dataset

  test "member collection hashes a sorted, independently reproducible manifest" do
    fields = %{"kind" => "example.tables", "source" => "fixture", "provenance" => %{}}
    ds = Dataset.collection!(fields, [{"b", "two"}, {"a", "one"}])
    # printf one > a && printf two > b && sha256sum a b | sha256sum
    assert ds.sha256 == "d17138d96382403690482a89da33475336ab36c046a6912a86badedd62301cb8"
    assert ds.byte_count == 6
    m = Dataset.to_map(ds)

    assert {:ok, ^ds} =
             m |> :json.encode() |> IO.iodata_to_binary() |> :json.decode() |> Dataset.from_map()

    for invalid <- [
          Map.put(m, "extra", 1),
          Map.put(m, "sha256", "bad"),
          Map.put(m, "byte_count", 7),
          Map.put(m, "members", Enum.reverse(m["members"])),
          Map.put(m, "members", List.duplicate(hd(m["members"]), 2))
        ] do
      assert {:error, :invalid_dataset} = Dataset.from_map(invalid)
    end

    for name <- ["../x", "/x", "x//y", "x\ny", "x\\y"] do
      assert_raise ArgumentError, fn -> Dataset.collection!(fields, [{name, "one"}]) end
    end
  end
end
