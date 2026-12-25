defmodule Orbital.Ccsds.Tdm.Writer do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Tdm.Builder, Tdm.Fields}
  alias Orbital.Ccsds.Ndm.Fields, as: Common
  import Orbital.Ccsds.Syntax.Writer

  def write(msg, opts, mode \\ :document)

  def write(%{header: %Orbital.Ccsds.Header{}, segments: segments} = msg, opts, mode)
      when is_list(segments) do
    version = Keyword.get(opts, :version, msg.header.version)
    format = Keyword.get(opts, :format, :kvn)
    unless format in [:kvn, :xml], do: ParseError.fail(:invalid_value, nil, "format")
    Builder.new(:tdm, version, nil)
    head = Map.reject(Common.header_fields(msg.header), fn {_, x} -> is_nil(x) end)
    Common.header(head, version, msg.header.comments, nil)

    header = [
      comments(msg.header.comments, format),
      fields(head, Fields.header(), format, version)
    ]

    if msg.segments == [], do: ParseError.fail(:missing_keyword, nil, "segment")
    segments = Enum.map(msg.segments, &segment(&1, format, version))

    Orbital.Ccsds.Ndm.Envelope.write(:tdm, version, format, header, segments, mode)
  end

  def write(_, _, _), do: ParseError.fail(:invalid_value, nil, "tdm")

  defp segment(
         %Orbital.Ccsds.Tdm.Segment{metadata: meta, observations: rows, comments: comments} =
           segment,
         format,
         version
       )
       when is_map(meta) and is_list(rows) and is_map(comments) do
    unless Map.keys(comments) -- [:metadata, :data] == [],
      do: ParseError.fail(:unexpected_comment, nil, "COMMENT")

    meta = [
      comments(segment.comments[:metadata] || [], format),
      fields(segment.metadata, Fields.metadata(), format, version)
    ]

    config = Builder.configuration(segment.metadata, version, nil)
    if segment.observations == [], do: ParseError.fail(:missing_observation, nil, "data")

    {rows, _} =
      Enum.map_reduce(segment.observations, %{}, fn
        {key, epoch, number}, last ->
          unless Fields.canonical(key), do: ParseError.fail(:unknown_keyword, nil, key)
          last = Builder.validate_epoch(config, last, version, key, epoch, nil)
          value = Fields.validate(key, number, nil) |> printable()
          {observation(format, key, epoch, value), last}

        _, _ ->
          ParseError.fail(:invalid_observation, nil, "observation")
      end)

    data = [comments(segment.comments[:data] || [], format), rows]

    case format do
      :kvn -> ["META_START\n", meta, "META_STOP\nDATA_START\n", data, "DATA_STOP\n"]
      :xml -> wrap("segment", [wrap("metadata", meta), wrap("data", data)])
    end
  end

  defp segment(_, _, _), do: ParseError.fail(:invalid_value, nil, "segment")

  defp observation(:kvn, key, epoch, value) do
    # All three tokens have already been validated and cannot contain line breaks.
    if byte_size(key) + byte_size(epoch) + byte_size(value) + 4 > 254,
      do: ParseError.fail(:invalid_line, nil, key)

    [key, " = ", epoch, " ", value, "\n"]
  end

  defp observation(:xml, key, epoch, value) do
    [
      "<observation>\n<EPOCH>",
      epoch,
      "</EPOCH>\n<",
      key,
      ">",
      value,
      "</",
      key,
      ">\n</observation>\n"
    ]
  end

  defp fields(m, keys, format, version) do
    for key <- Map.keys(m) -- keys, do: ParseError.fail(:unknown_keyword, nil, key)

    for key <- keys, Map.has_key?(m, key) do
      Fields.version!(key, version, nil)
      field(format, key, Fields.validate(key, m[key], nil) |> printable())
    end
  end

  defp printable(x) when is_float(x), do: Orbital.Ccsds.Number.format(x)
  defp printable(x), do: to_string(x)

  defp comments(values, format) when is_list(values),
    do:
      Enum.map(values, fn text ->
        if !is_binary(text) or String.trim(text) != text or
             :binary.match(text, ["\n", "\r"]) != :nomatch,
           do: ParseError.fail(:invalid_value, nil, "COMMENT")

        if format == :kvn, do: kvn_line(["COMMENT ", text]), else: field(format, "COMMENT", text)
      end)

  defp comments(_, _), do: ParseError.fail(:invalid_value, nil, "COMMENT")

  defp field(:kvn, key, value), do: kvn_line([key, " = ", value])
  defp field(:xml, key, value), do: ["<", key, ">", escape(value), "</", key, ">\n"]
end
