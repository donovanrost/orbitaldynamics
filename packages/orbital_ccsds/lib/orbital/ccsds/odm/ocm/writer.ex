defmodule Orbital.Ccsds.Ocm.Writer do
  @moduledoc false
  alias Orbital.Ccsds.{Ndm, Number, ParseError}
  alias Orbital.Ccsds.Ocm.{Block, Builder, Fields, History}
  import Orbital.Ccsds.Syntax.Writer, only: [escape: 1, wrap: 2]

  def write(msg, opts) do
    fmt = Keyword.get(opts, :format, :kvn)
    unless fmt in [:kvn, :xml], do: ParseError.fail(:invalid_option, nil, "format")

    if Keyword.get(opts, :version, msg.header.version) != "3.0",
      do: ParseError.fail(:unsupported_version, nil, "CCSDS_OCM_VERS")

    b = Builder.version(%Builder{format: fmt, sink: fn _, _ -> nil end}, msg.header.version, nil)
    h = Map.reject(Ndm.Fields.header_fields(msg.header), fn {_, v} -> is_nil(v) end)
    {head, b} = section(%Block{kind: :header, fields: h, comments: msg.header.comments}, b)
    {meta, b} = section(%Block{kind: :metadata, fields: msg.metadata, comments: msg.comments}, b)

    blocks = [
      trajectory: msg.trajectories,
      physical: List.wrap(msg.physical),
      covariance: msg.covariances,
      maneuver: msg.maneuvers,
      perturbations: List.wrap(msg.perturbations),
      orbit_determination: List.wrap(msg.orbit_determination),
      user_defined: List.wrap(msg.user_defined)
    ]

    {data, b} =
      Enum.map_reduce(blocks, b, fn {kind, items}, b ->
        Enum.map_reduce(items, b, fn
          %Block{kind: ^kind} = block, b -> section(block, b)
          _, _ -> ParseError.fail(:unexpected_block, nil, kind)
        end)
      end)

    Builder.finish(b, nil)
    body = if fmt == :xml, do: wrap("segment", [meta, wrap("data", data)]), else: [meta, data]
    Ndm.Envelope.write(:ocm, "3.0", fmt, head, body)
  end

  defp section(%Block{kind: kind} = block, b) do
    b = if kind == :header, do: b, else: Builder.open(b, kind, nil)

    comments =
      Enum.map(block.comments, fn t ->
        clean(t, "COMMENT")

        if b.format == :kvn,
          do: line(["COMMENT ", t]),
          else: ["<COMMENT>", escape(t), "</COMMENT>\n"]
      end)

    fields = Fields.defaults(kind, block.fields, nil)

    keys =
      if kind == :user_defined,
        do: Enum.sort(Map.keys(fields)),
        else: Enum.map(Fields.table(kind), &elem(&1, 0))

    for k <- Map.keys(fields) -- keys, do: ParseError.fail(:unknown_keyword, nil, k)

    {entries, b} =
      Enum.map_reduce(Enum.filter(keys, &Map.has_key?(fields, &1)), b, fn k, b ->
        unit = if kind != :user_defined, do: elem(Fields.spec(kind, k, nil), 1)
        v = field_value(kind, k, fields[k], b.format)
        clean(v, k)
        b = Builder.field(b, k, v, unit, nil)
        {entry(b.format, k, v, unit), b}
      end)

    {rows, b} =
      if kind in [:trajectory, :covariance, :maneuver] do
        b = Builder.prepare(b, nil)
        {tag, _, composition} = b.layout

        History.map_batches(block.rows, b, fn row, b ->
          {wire_row, values} = wire_values(row)
          b = Builder.advance(b, wire_row, nil)

          if is_nil(composition) and not Enum.all?(tl(values), &is_number/1),
            do: ParseError.fail(:invalid_number, nil, tag)

          text = Enum.map_join(values, " ", &render(&1, tag))

          if composition, do: clean(text, tag)

          encoded =
            cond do
              b.format == :kvn -> line(text)
              composition != nil -> entry(:xml, tag, text, nil)
              true -> "<" <> tag <> ">" <> text <> "</" <> tag <> ">\n"
            end

          {encoded, b}
        end)
      else
        unless block.rows == [], do: ParseError.fail(:unexpected_line, nil, kind)
        {[], b}
      end

    content = [comments, entries, rows]
    tag = Builder.sections()[kind]

    data =
      cond do
        kind == :header -> content
        b.format == :xml -> wrap(if(kind == :metadata, do: "metadata", else: tag), content)
        true -> [String.upcase(tag), "_START\n", content, String.upcase(tag), "_STOP\n"]
      end

    {data, Builder.close(b, kind, nil)}
  end

  # Check order and usable bounds against the transmitted time. Rounding
  # a long mantissa can collapse two distinct binary64 tags into one.
  defp wire_values(row) when is_tuple(row) and tuple_size(row) > 0 and is_float(elem(row, 0)) do
    [t | rest] = Tuple.to_list(row)
    text = Number.format(t)

    rounded =
      if byte_size(text) >= 17, do: put_elem(row, 0, :erlang.binary_to_float(text)), else: row

    {rounded, [text | rest]}
  end

  defp wire_values(row) when is_tuple(row), do: {row, Tuple.to_list(row)}
  defp wire_values(_), do: ParseError.fail(:invalid_row_width, nil, "data")

  # XML epochType accepts decimal offsets but excludes exponent notation.
  defp field_value(kind, key, v, :xml) when is_float(v) do
    if kind != :user_defined and elem(Fields.spec(kind, key, nil), 0) == :tag do
      case String.split(Number.format(v), "e") do
        [s] ->
          s

        [mantissa, exponent] ->
          digits = mantissa |> String.trim_leading("-") |> String.replace(".", "")
          point = 1 + String.to_integer(exponent)
          sign = if v < 0, do: "-", else: ""

          cond do
            point <= 0 ->
              sign <> "0." <> String.duplicate("0", -point) <> digits

            point >= byte_size(digits) ->
              sign <> String.pad_trailing(digits, point, "0")

            true ->
              {a, b} = String.split_at(digits, point)
              sign <> a <> "." <> b
          end
      end
    else
      render(v, key)
    end
  end

  defp field_value(_, key, v, _), do: render(v, key)

  defp line(data) do
    if IO.iodata_length(data) > 1_048_576, do: ParseError.fail(:invalid_line, nil, "KVN")
    [data, "\n"]
  end

  defp clean(text, k) do
    unless String.valid?(text) and byte_size(text) <= 1_048_576 and
             not Regex.match?(~r/[\x00-\x08\x0A-\x1F]/, text),
           do: ParseError.fail(:invalid_character, nil, k)
  end

  defp entry(:kvn, k, v, u), do: line([k, " = ", v, if(u, do: [" [", u, "]"], else: [])])

  defp entry(:xml, "USER_DEFINED_" <> name, v, _),
    do: ["<USER_DEFINED parameter=\"", escape(name), "\">", escape(v), "</USER_DEFINED>\n"]

  defp entry(:xml, k, v, u),
    do: ["<", k, if(u, do: [" units=\"", u, "\""], else: []), ">", escape(v), "</", k, ">\n"]

  defp render(v, _) when is_number(v), do: Number.format(v)
  defp render(v, _) when is_binary(v), do: v
  defp render(:on, _), do: "ON"
  defp render(:off, _), do: "OFF"
  defp render({x, y, z}, k), do: Enum.map_join([x, y, z], " ", &render(&1, k))
  defp render(_, k), do: ParseError.fail(:invalid_value, nil, k)
end
