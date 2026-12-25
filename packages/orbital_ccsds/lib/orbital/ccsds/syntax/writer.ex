defmodule Orbital.Ccsds.Syntax.Writer do
  @moduledoc false
  alias Orbital.Ccsds.ParseError
  def wrap(tag, body), do: ["<", tag, ">\n", body, "</", tag, ">\n"]

  def kvn_line(content) do
    bytes = IO.iodata_to_binary(content)

    if byte_size(bytes) > 254 or :binary.match(bytes, ["\r", "\n"]) != :nomatch,
      do: ParseError.fail(:invalid_line, nil, "KVN")

    [bytes, "\n"]
  end

  def text!(text, key, format) do
    unless is_binary(text) and
             if(format == :kvn,
               do: not Regex.match?(~r/[^ -~]/, text),
               else:
                 byte_size(text) <= 1_048_576 and String.valid?(text) and
                   not Regex.match?(~r/[\x00-\x08\x0B-\x1F\x{FFFE}\x{FFFF}]/u, text)
             ),
           do: ParseError.fail(:invalid_character, nil, key)

    text
  end

  def escape(text) do
    if :binary.match(text, ["&", "<", ">", "\""]) == :nomatch do
      text
    else
      text
      |> String.replace("&", "&amp;")
      |> String.replace("<", "&lt;")
      |> String.replace(">", "&gt;")
      |> String.replace("\"", "&quot;")
    end
  end
end
