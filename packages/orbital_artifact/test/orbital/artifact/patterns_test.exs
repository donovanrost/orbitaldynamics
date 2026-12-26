defmodule Orbital.Artifact.PatternsTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Patterns

  test "digest prefixes quote literal dots and reject unsupported punctuation" do
    pattern = Regex.compile!(Patterns.sha256("source_1.sha256:"))
    digest = String.duplicate("a", 64)
    assert Regex.match?(pattern, "source_1.sha256:" <> digest)
    refute Regex.match?(pattern, "source_1Xsha256:" <> digest)

    for prefix <- ["", "a-b", "a#b", "a b", "a\n"] do
      assert_raise ArgumentError, fn -> Patterns.sha256(prefix) end
    end
  end
end
