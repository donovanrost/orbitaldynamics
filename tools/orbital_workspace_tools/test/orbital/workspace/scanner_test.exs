defmodule Orbital.Workspace.Rename.ScannerTest do
  use ExUnit.Case, async: true

  alias Orbital.Workspace.Rename.Scanner

  defp pieces(source) do
    for {type, start, stop} <- Scanner.scan(source),
        do: {type, binary_part(source, start, stop - start)}
  end

  defp types_of(source, text) do
    for {type, piece} <- pieces(source), String.contains?(piece, text), do: type
  end

  test "segments cover the whole source" do
    source = "a = 1 # note\nb = \"x\" <> 'y'\n"
    assert pieces(source) |> Enum.map(&elem(&1, 1)) |> Enum.join() == source
  end

  test "separates comments, strings and code" do
    source = "x = Foo.Bar # Old.Comment\ny = \"Old.String\"\n"
    assert :code in types_of(source, "Foo.Bar")
    assert [:comment] = types_of(source, "Old.Comment")
    assert [:string] = types_of(source, "Old.String")
  end

  test "treats interpolated code as code" do
    source = ~S|"a #{Old.Mod.f("q}")} b"|
    assert [:code] = types_of(source, "Old.Mod")
    assert :string in types_of(source, "q}")
    assert :string in types_of(source, " b")
  end

  test "handles heredocs, sigils and character literals" do
    source =
      Enum.join(
        [
          "@doc \"\"\"",
          "  Old.Doc # not a comment",
          "  \"\"\"",
          "x = ~s(Old.Sigil) <> <<?\", ?\#>>",
          "Old.Code",
          ""
        ],
        "\n"
      )

    assert [:string] = types_of(source, "Old.Doc")
    assert [:string] = types_of(source, "Old.Sigil")
    assert [:code] = types_of(source, "Old.Code")
    refute :comment in types_of(source, "not a comment")
  end

  test "a question mark after an identifier is not a character literal" do
    source = "if valid?(x), do: \"Old.A\"\nOld.B\n"
    assert [:string] = types_of(source, "Old.A")
    assert [:code] = types_of(source, "Old.B")
  end

  test "escaped quotes do not end a string" do
    source = ~S|x = "a \" Old.Mod \" b"| <> "\nOld.After\n"
    assert [:string] = types_of(source, "Old.Mod")
    assert [:code] = types_of(source, "Old.After")
  end
end
