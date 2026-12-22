defmodule Orbital.Ccsds.Ndm.Xml do
  @moduledoc false
  alias Orbital.Ccsds.ParseError
  @xmlns ["", "urn:ccsds:schema:ndmxml"]

  def decode(bytes, collection, families, init \\ nil) do
    rows = reduce(bytes, collection, families, init, [], fn msg, acc -> [msg | acc] end)

    case {collection, Enum.reverse(rows)} do
      {true, messages} -> messages
      {false, [message]} -> message
      _ -> ParseError.fail(:unsupported_message, nil, "root")
    end
  end

  def reduce(bytes, collection, families, init, acc, fun) do
    state = %{
      collection: collection,
      families: families,
      init: init,
      family: nil,
      stack: [],
      messages: acc,
      emit: fun,
      started: false,
      builder: nil,
      text: [],
      attr: %{},
      row: %{},
      wrappers: MapSet.new(),
      seen: MapSet.new()
    }

    result = Orbital.Ccsds.Syntax.Xml.reduce(bytes, state, &handle/3)
    unless result.started, do: ParseError.fail(:unsupported_message, nil, "root")
    result.messages
  end

  defp handle({:startElement, ns, name, _, attrs}, line, s) do
    tag = List.to_string(name)

    unless ns == [] or List.to_string(ns) in @xmlns,
      do: ParseError.fail(:unexpected_namespace, line, tag)

    if List.first(s.stack) == "ndm" and tag != "COMMENT" and not is_map_key(s.families, tag),
      do: ParseError.fail(:unsupported_message, line, tag)

    attrs =
      if attrs == [],
        do: %{},
        else:
          Map.new(attrs, fn {uri, _, k, v} ->
            key = List.to_string(k)

            allowed =
              case {List.to_string(uri), tag} do
                {"http://www.w3.org/2001/XMLSchema-instance", root}
                when root == "ndm" or is_map_key(s.families, root) ->
                  key in ["schemaLocation", "noNamespaceSchemaLocation"]

                {"", root} when is_map_key(s.families, root) ->
                  key in ["id", "version"]

                {"", _} ->
                  s.family && s.family.attribute?(tag, key, List.first(s.stack))

                _ ->
                  false
              end

            unless allowed, do: ParseError.fail(:unexpected_attribute, line, key)
            {key, List.to_string(v)}
          end)

    unless whitespace?(s.text), do: ParseError.fail(:unexpected_text, line, tag)
    parent = List.first(s.stack)
    s = start(s, parent, tag, attrs, line)
    %{s | stack: [tag | s.stack], text: [], attr: attrs}
  end

  defp handle({:endElement, _, _, _}, line, %{stack: [tag | rest]} = s) do
    raw =
      case s.text do
        [] -> ""
        [one] -> one
        many -> many |> Enum.reverse() |> IO.iodata_to_binary()
      end

    text =
      if tag == "COMMENT" and s.builder != nil and s.builder.type in [:apm, :aem],
        do: raw,
        else: Orbital.Ccsds.Syntax.Whitespace.trim(raw)

    if text != "" and
         (tag in ["ndm", "body", "data", "segment"] or
            (s.family && s.family.container?(tag)) == true or
            Map.has_key?(s.families, tag)),
       do: ParseError.fail(:unexpected_text, line, tag)

    s = stop(s, List.first(rest), tag, text, line)
    %{s | stack: rest, text: []}
  end

  defp handle({:characters, chars}, _, s),
    do: %{s | text: [:unicode.characters_to_binary(chars) | s.text]}

  defp handle({:startDTD, _, _, _}, line, _), do: ParseError.fail(:invalid_xml, line, "DOCTYPE")
  defp handle(_, _, s), do: s

  defp whitespace?([]), do: true

  defp whitespace?(pieces),
    do: Enum.all?(pieces, &(Orbital.Ccsds.Syntax.Whitespace.trim(&1) == ""))

  defp start(%{collection: :auto} = s, nil, "ndm", _, _), do: %{s | collection: true}
  defp start(%{collection: true} = s, nil, "ndm", _, _), do: s

  defp start(%{started: false} = s, "ndm", "COMMENT", _, _), do: s

  defp start(s, parent, tag, attrs, line) when parent in [nil, "ndm"] do
    unless Map.has_key?(s.families, tag) and parent == "ndm" == (s.collection == true),
      do: ParseError.fail(:unsupported_message, line, tag)

    unless attrs["id"] == "CCSDS_#{String.upcase(tag)}_VERS",
      do: ParseError.fail(:invalid_value, line, "id")

    {type, family} = Map.fetch!(s.families, tag)
    builder = family.new(type, attrs["version"], line)
    builder = if s.init, do: s.init.(builder), else: builder
    %{s | family: family, builder: builder, seen: MapSet.new()}
  end

  defp start(s, parent, tag, _, line)
       when is_map_key(s.families, parent) and tag in ["header", "body"] do
    if tag in s.seen or (tag == "body" and "header" not in s.seen),
      do: ParseError.fail(:unexpected_block, line, tag)

    %{s | seen: MapSet.put(s.seen, tag)}
  end

  defp start(s, "body", "segment", _, line) do
    if "segment" in s.seen and s.builder.type not in [:oem, :tdm, :cdm, :aem],
      do: ParseError.fail(:unexpected_block, line, "segment")

    %{
      s
      | wrappers: MapSet.new(),
        seen:
          s.seen |> MapSet.put("segment") |> MapSet.delete("metadata") |> MapSet.delete("data")
    }
  end

  defp start(s, "segment", tag, _, line) when tag in ["metadata", "data"] do
    if tag in s.seen or (tag == "data" and "metadata" not in s.seen),
      do: ParseError.fail(:unexpected_block, line, tag)

    b =
      if tag == "metadata",
        do: s.family.metadata(s.builder, line),
        else: s.builder

    %{s | builder: b, seen: MapSet.put(s.seen, tag)}
  end

  defp start(%{family: nil}, _, tag, _, line), do: ParseError.fail(:unexpected_block, line, tag)
  defp start(s, parent, tag, attrs, line), do: s.family.start(s, parent, tag, attrs, line)

  defp stop(s, _, tag, _, line) when is_map_key(s.families, tag) do
    unless Enum.all?(~w(header body segment metadata data), &MapSet.member?(s.seen, &1)),
      do: ParseError.fail(:missing_keyword, line, "segment")

    msg = s.family.finish(s.builder, line)
    %{s | messages: s.emit.(msg, s.messages), started: true, builder: nil, family: nil}
  end

  defp stop(s, "body", "segment", _, line) do
    unless "data" in s.seen, do: ParseError.fail(:missing_keyword, line, "data")
    s
  end

  defp stop(s, "ndm", "COMMENT", _, _), do: s
  defp stop(s, _, "ndm", _, _), do: s
  defp stop(s, parent, tag, val, line), do: s.family.stop(s, parent, tag, val, line)
end
