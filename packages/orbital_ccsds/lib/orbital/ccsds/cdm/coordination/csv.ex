defmodule Orbital.Ccsds.Cdm.Coordination.Csv do
  @moduledoc false
  alias Orbital.Ccsds.ParseError
  alias Orbital.Ccsds.Cdm.Coordination.Fields

  defstruct pattern: nil,
            header: nil,
            line: 1,
            start: 1,
            member: 1,
            carry: "",
            fields: [],
            parts: [],
            mode: :start,
            rows: []

  def new, do: %__MODULE__{pattern: :binary.compile_pattern([",", "\n", "\r", "\""])}

  def feed(s, :eof) do
    if s.carry == "\r", do: invalid(s)

    s =
      if s.mode != :start or s.fields != [], do: scan(s.carry <> "\n", %{s | carry: ""}), else: s

    if s.mode != :start or s.header == nil, do: invalid(s)
    drain(s)
  end

  def feed(s, bytes), do: drain(scan(s.carry <> bytes, %{s | carry: ""}))
  defp drain(s), do: {Enum.reverse(s.rows), %{s | rows: []}}

  # Keep split fields as reversed fragments. Only a pending quote or CR
  # needs one byte of lookahead from the next chunk.
  defp scan("", s), do: s
  defp scan(<<34, rest::binary>>, %{mode: :start} = s), do: quoted(rest, s, [])
  defp scan(bytes, %{mode: :quoted} = s), do: quoted(bytes, s, s.parts)

  defp scan(bytes, s) do
    case :binary.match(bytes, s.pattern) do
      :nomatch ->
        %{s | mode: :plain, parts: [bytes | s.parts]}

      {i, _} ->
        <<part::binary-size(^i), rest::binary>> = bytes

        if rest == "\r" do
          %{s | mode: :plain, parts: [part | s.parts], carry: rest}
        else
          value = join(part, s.parts)
          s = if s.mode == :plain, do: %{s | mode: :start, parts: []}, else: s
          end_field(value, rest, s)
        end
    end
  end

  defp quoted(bytes, s, parts) do
    case :binary.match(bytes, "\"") do
      :nomatch ->
        %{s | mode: :quoted, parts: [bytes | parts]}

      {i, _} ->
        <<part::binary-size(^i), ?\", rest::binary>> = bytes

        case rest do
          <<?\", tail::binary>> ->
            quoted(tail, s, ["\"", part | parts])

          tail when tail in ["", "\r"] ->
            %{s | mode: :quoted, parts: [part | parts], carry: "\"" <> tail}

          _ ->
            value = join(part, parts)

            end_field(value, rest, %{
              s
              | mode: :start,
                parts: [],
                line: s.line + length(:binary.matches(value, "\n"))
            })
        end
    end
  end

  defp join(part, []), do: part
  defp join(part, parts), do: IO.iodata_to_binary(Enum.reverse([part | parts]))

  defp end_field(value, <<",", rest::binary>>, s),
    do: scan(rest, %{s | fields: [value | s.fields]})

  defp end_field(value, <<"\r\n", rest::binary>>, s), do: row(value, rest, s)
  defp end_field(value, <<"\n", rest::binary>>, s), do: row(value, rest, s)
  defp end_field(_, _, s), do: invalid(s)

  defp row(value, rest, s) do
    cells = Enum.reverse([value | s.fields])
    next = %{s | line: s.line + 1, start: s.line + 1, fields: []}

    if s.header do
      result =
        try do
          if length(cells) != length(s.header),
            do: ParseError.fail(:invalid_row_width, s.start, "CSV")

          {:ok, Fields.flat(Enum.zip(s.header, cells), :csv, s.start)}
        rescue
          e in ParseError -> {:error, ParseError.member(e, s.member)}
        end

      scan(rest, %{next | rows: [result | s.rows], member: s.member + 1})
    else
      Enum.reduce(cells, %{}, fn key, seen ->
        if is_map_key(seen, key), do: ParseError.fail(:duplicate_keyword, 1, key)
        Map.put(seen, key, true)
      end)

      scan(rest, %{next | header: Enum.map(cells, &Fields.column(&1, 1))})
    end
  end

  defp invalid(s) do
    ParseError.fail(:invalid_csv, s.start, "CSV")
  rescue
    e in ParseError -> raise ParseError.member(e, s.member)
  end
end
