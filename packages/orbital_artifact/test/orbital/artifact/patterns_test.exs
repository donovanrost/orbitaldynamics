defmodule Orbital.Artifact.PatternsTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Patterns

  test "engine-dependent character classes are not portable" do
    for token <- ~S(\s \S \d \D \w \W) |> String.split() do
      refute Patterns.portable?("^#{token}+$")
    end

    assert Patterns.portable?(Patterns.nonblank())
  end

  test "digest prefixes quote literal dots and reject unsupported punctuation" do
    pattern = Regex.compile!(Patterns.sha256("source_1.sha256:"), [:dollar_endonly])
    digest = String.duplicate("a", 64)
    assert Regex.match?(pattern, "source_1.sha256:" <> digest)
    refute Regex.match?(pattern, "source_1Xsha256:" <> digest)

    for prefix <- ["", "a-b", "a#b", "a b", "a\n"] do
      assert_raise ArgumentError, fn -> Patterns.sha256(prefix) end
    end
  end

  test "dataset paths exclude exactly empty, dot and parent segments" do
    pattern =
      Orbital.Artifact.Dataset.schema()["properties"]["members"]["items"]["properties"]["name"][
        "pattern"
      ]

    regex = Regex.compile!(pattern, [:dollar_endonly])

    old =
      ~r"^(?!\.{1,2}(?:/|(?![\s\S])))[A-Za-z0-9._-]+(?:/(?!\.{1,2}(?:/|(?![\s\S])))[A-Za-z0-9._-]+)*(?![\s\S])"

    check_paths("", 6, old, regex)
  end

  defp check_paths(path, depth, old, regex) do
    assert Regex.match?(old, path) == Regex.match?(regex, path), inspect(path)

    if depth > 0 do
      for char <- ~c"a./-Z\n", do: check_paths(<<path::binary, char>>, depth - 1, old, regex)
    end
  end
end
