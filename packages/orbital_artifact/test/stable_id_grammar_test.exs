defmodule Orbital.Artifact.StableIdGrammarTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.StableIdValidation

  test "byte matcher agrees with the published ASCII alphabet and strict end of input" do
    :rand.seed(:exsss, {10, 21, 36})
    alphabet = ~c"abcXYZ190._:@-" ++ [0, 10, 255]

    random =
      for _ <- 1..1000 do
        for _ <- 1..:rand.uniform(32), into: <<>>, do: <<Enum.random(alphabet)>>
      end

    cases = ["", "a\n", "\na", <<0>>, <<0xC3, 0x28>>, nil, :a, 1, [], %{}]
    bytes = for byte <- 0..255, value <- [<<byte>>, <<byte, ?a>>, <<?a, byte>>], do: value
    regex = ~r/\A[A-Za-z0-9][A-Za-z0-9._:@-]*\z/

    for input <- cases ++ bytes ++ random do
      expected = is_binary(input) and String.valid?(input) and Regex.match?(regex, input)
      assert StableIdValidation.valid?(input) == expected, inspect(input)
    end
  end
end
