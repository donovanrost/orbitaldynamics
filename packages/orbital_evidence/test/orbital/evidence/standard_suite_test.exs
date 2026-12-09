defmodule Orbital.Evidence.StandardSuiteTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Encoding
  alias Orbital.Evidence.StandardSuite

  @tag :tmp_dir
  test "verifies the member set and bytes before returning the bytes to compare", %{tmp_dir: dir} do
    manifest = %{
      "id" => "test",
      "version" => "1",
      "url" => "offline",
      "members" => %{"sample" => Encoding.sha256_hex("original")}
    }

    File.write!(Path.join(dir, "suite.json"), JSON.encode!(manifest))
    sample = Path.join(dir, "sample")
    assert_raise ArgumentError, ~r/member set/, fn -> StandardSuite.read!(dir) end
    File.write!(sample, "original")
    suite = StandardSuite.read!(dir)
    assert suite.members == %{"sample" => "original"}
    assert Enum.map(suite.descriptor.members, & &1["name"]) == ["sample", "suite.json"]
    File.write!(sample, "changed")
    assert_raise ArgumentError, ~r/SHA-256 mismatch/, fn -> StandardSuite.read!(dir) end
    File.write!(sample, "original")
    File.write!(Path.join(dir, "extra"), "extra")
    assert_raise ArgumentError, ~r/member set/, fn -> StandardSuite.read!(dir) end
  end
end
