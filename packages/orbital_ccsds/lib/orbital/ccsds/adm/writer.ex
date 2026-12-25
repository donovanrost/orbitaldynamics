defmodule Orbital.Ccsds.Adm.Writer do
  @moduledoc false
  alias Orbital.Ccsds.{
    Adm.Builder,
    Adm.Block,
    Adm.Fields,
    Adm.Layout,
    Adm.Segment,
    Ndm,
    ParseError
  }

  import Orbital.Ccsds.Syntax.Writer

  def write(msg, type, opts, mode \\ :document)

  def write(%{header: %Orbital.Ccsds.Header{}} = msg, type, opts, mode) do
    v = msg.header.version
    format = Keyword.get(opts, :format, :kvn)
    unless format in [:kvn, :xml], do: ParseError.fail(:invalid_value, nil, "format")

    if Keyword.get(opts, :version, v) != v,
      do: ParseError.fail(:unsupported_version, nil, "version")

    b = Builder.new(type, v, nil)
    fields = Ndm.Fields.header_fields(msg.header) |> Map.reject(fn {_, x} -> is_nil(x) end)
    Ndm.Fields.header(fields, v, msg.header.comments, nil)
    head = [comments(msg.header.comments, format), ordered(fields, Fields.header(v), format)]

    unless is_list(msg.segments) and msg.segments != [] and
             (type == :aem or length(msg.segments) == 1),
           do: ParseError.fail(:invalid_block, nil, "segment")

    {segments, _} = Enum.map_reduce(msg.segments, b, fn s, acc -> segment(s, acc, format) end)
    Ndm.Envelope.write(type, v, format, head, segments, mode)
  end

  def write(_, _, _, _), do: ParseError.fail(:invalid_value, nil, "header")

  defp segment(%Segment{} = s, b, f)
       when is_map(s.metadata) and is_list(s.blocks) and is_list(s.samples) do
    b = Builder.close_meta(%{b | section: :metadata, segment: s}, nil)

    m = [
      comments(s.metadata_comments, f),
      ordered(s.metadata, Fields.metadata(b.type, b.version), f)
    ]

    d =
      case b.type do
        :aem ->
          if s.samples == [] or s.epoch != nil or s.blocks != [],
            do: ParseError.fail(:invalid_block, nil, "data")

          {rows, _} =
            Enum.map_reduce(s.samples, nil, fn tuple, last -> row(tuple, b, last, f) end)

          rows

        :apm ->
          if s.blocks == [] or s.epoch == nil or s.samples != [],
            do: ParseError.fail(:invalid_block, nil, "data")

          Block.validate_order!(s.blocks, b.version, nil)
          Fields.epoch(s.epoch, s.metadata["TIME_SYSTEM"], nil, "EPOCH")
          epoch = if f == :kvn or b.version == "2.0", do: field("EPOCH", s.epoch, f), else: []
          [epoch, Enum.map(s.blocks, &block(&1, b.version, s, f))]
      end

    data = [comments(s.data_comments, f), d]

    encoded =
      case {b.type, f} do
        {_, :xml} -> wrap("segment", [wrap("metadata", m), wrap("data", data)])
        {:apm, :kvn} -> [m, data]
        {:aem, :kvn} -> ["META_START\n", m, "META_STOP\nDATA_START\n", data, "DATA_STOP\n"]
      end

    {encoded, b}
  end

  defp segment(_, _, _), do: ParseError.fail(:invalid_block, nil, "segment")

  defp row(tuple, b, last, f) when is_tuple(tuple) do
    case Tuple.to_list(tuple) do
      [epoch | values] when length(values) == length(b.columns) ->
        time = Fields.epoch(epoch, b.segment.metadata["TIME_SYSTEM"], nil, "EPOCH")
        {left, right} = b.span

        if time < left or time > right or (last && time <= last),
          do: ParseError.fail(:invalid_epoch_order, nil, "EPOCH")

        pairs =
          Enum.zip_with(b.columns, values, fn key, n ->
            Fields.check_number!(n, key, nil)
            {key, printed(n, f, key)}
          end)

        result =
          if f == :kvn do
            kvn_line([epoch, Enum.map(pairs, fn {_, v} -> [" ", v] end)])
          else
            type = b.segment.metadata["ATTITUDE_TYPE"]

            wrap(
              "attitudeState",
              wrap(Layout.row_tag(type, b.version), [
                field("EPOCH", epoch, :xml),
                grouped(pairs, b.version, type)
              ])
            )
          end

        {result, time}

      _ ->
        ParseError.fail(:invalid_row, nil, "attitudeState")
    end
  end

  defp row(_, _, _, _), do: ParseError.fail(:invalid_row, nil, "attitudeState")

  defp block(%Block{} = block, v, s, f) do
    Block.validate!(block, v, nil)

    pairs =
      Enum.map(block.fields, fn {k, val} ->
        text = if is_number(val), do: printed(val, f, k), else: val
        unless is_binary(text), do: ParseError.fail(:invalid_value, nil, k)
        Block.value(k, text, nil, s.metadata["TIME_SYSTEM"], nil)
        {k, text}
      end)

    cs = comments(block.comments, f)

    case {f, v} do
      {:kvn, "1.0"} ->
        [cs, Enum.map(pairs, fn {k, x} -> field(k, x, f) end)]

      {:kvn, _} ->
        [
          block.type,
          "_START\n",
          cs,
          Enum.map(pairs, fn {k, x} -> field(k, x, f) end),
          block.type,
          "_STOP\n"
        ]

      {:xml, _} ->
        epoch = if v == "1.0" and block.type == "QUAT", do: field("EPOCH", s.epoch, f), else: []
        wrap(Map.fetch!(Layout.blocks(v), block.type), [cs, epoch, grouped(pairs, v, block.type)])
    end
  end

  defp printed(n, _, _) when is_integer(n), do: Integer.to_string(n)

  defp printed(n, format, key) do
    text = :erlang.float_to_binary(n, [:short])

    if format == :kvn and byte_size(text) > 17 do
      # KVN admits sixteen decimal digits. Preserve the value or report that conversion is impossible.
      shorter = Orbital.Ccsds.Number.format(n)

      if Orbital.Ccsds.Number.read(shorter, nil, key) != n,
        do: ParseError.fail(:unrepresentable_number, nil, key)

      shorter
    else
      text
    end
  end

  defp grouped(pairs, v, type) do
    pairs
    |> Enum.chunk_by(fn {k, _} -> Layout.group(k, v, type) end)
    |> Enum.map(fn [{first, _} | _] = items ->
      group = Layout.group(first, v, type)

      leaves =
        items
        |> Enum.with_index(1)
        |> Enum.map(fn {{k, x}, i} ->
          if group in ~w(rotationRates rotationAngles) do
            attr = if group == "rotationRates", do: "rate", else: "angle"
            tag = "rotation#{i}"
            ["<", tag, " ", attr, "=\"", k, "\">", escape(x), "</", tag, ">\n"]
          else
            field(k, x, :xml)
          end
        end)

      if group, do: wrap(group, leaves), else: leaves
    end)
  end

  defp ordered(map, keys, f) do
    case Map.keys(map) -- keys do
      [] -> for k <- keys, Map.has_key?(map, k), do: field(k, map[k], f)
      [k | _] -> ParseError.fail(:unknown_keyword, nil, k)
    end
  end

  defp ascii!(text, key) do
    unless is_binary(text) and not Regex.match?(~r/[^ -~]/, text),
      do: ParseError.fail(:invalid_character, nil, key)

    text
  end

  defp comments(list, :kvn), do: Enum.map(list, &kvn_line(["COMMENT ", ascii!(&1, "COMMENT")]))
  defp comments(list, :xml), do: Enum.map(list, &field("COMMENT", &1, :xml))
  defp field(k, v, :kvn) when is_binary(v), do: kvn_line([k, " = ", ascii!(v, k)])
  defp field(k, v, :xml) when is_binary(v), do: ["<", k, ">", escape(v), "</", k, ">\n"]
  defp field(k, _, _), do: ParseError.fail(:invalid_value, nil, k)
end
