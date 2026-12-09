defmodule Orbital.Ccsds.Odm.Xml do
  @moduledoc false
  alias Orbital.Ccsds.ParseError
  alias Orbital.Ccsds.Odm.{Builder, Fields}
  @types %{"opm" => :opm, "omm" => :omm, "oem" => :oem}
  @groups %{
    "header" => :header,
    "metadata" => :metadata,
    "stateVector" => :state,
    "meanElements" => :mean,
    "keplerianElements" => :keplerian,
    "spacecraftParameters" => :spacecraft,
    "tleParameters" => :tle,
    "covarianceMatrix" => :covariance,
    "maneuverParameters" => :maneuver,
    "userDefinedParameters" => :user
  }
  @xmlns ["", "urn:ccsds:schema:ndmxml"]

  def decode(bytes, collection) do
    state = %{
      collection: collection,
      stack: [],
      messages: [],
      builder: nil,
      text: [],
      attr: %{},
      row: %{},
      wrappers: MapSet.new(),
      seen: MapSet.new()
    }

    result = Orbital.Ccsds.Syntax.Xml.reduce(bytes, state, &handle/3)

    case {collection, Enum.reverse(result.messages)} do
      {true, [_ | _] = messages} -> messages
      {false, [message]} -> message
      _ -> ParseError.fail(:unsupported_message, nil, "root")
    end
  end

  defp handle({:startElement, ns, name, _, attrs}, line, s) do
    tag = List.to_string(name)
    unless List.to_string(ns) in @xmlns, do: ParseError.fail(:unexpected_namespace, line, tag)

    attrs =
      Map.new(attrs, fn {uri, _, k, v} ->
        key = List.to_string(k)

        allowed =
          case {List.to_string(uri), tag} do
            {"http://www.w3.org/2001/XMLSchema-instance", root}
            when root in ["ndm", "opm", "omm", "oem"] ->
              key in ["schemaLocation", "noNamespaceSchemaLocation"]

            {"", root} when is_map_key(@types, root) ->
              key in ["id", "version"]

            {"", "USER_DEFINED"} ->
              key == "parameter"

            {"", _} ->
              key == "units" and List.first(s.stack) in Map.keys(@groups)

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
    text = s.text |> Enum.reverse() |> IO.iodata_to_binary() |> String.trim()

    if text != "" and
         (tag in ["ndm", "body", "data", "segment"] or Map.has_key?(@groups, tag) or
            Map.has_key?(@types, tag)),
       do: ParseError.fail(:unexpected_text, line, tag)

    s = stop(s, List.first(rest), tag, text, line)
    %{s | stack: rest, text: []}
  end

  defp handle({:characters, chars}, _, s),
    do: %{s | text: [:unicode.characters_to_binary(chars) | s.text]}

  defp handle({:startDTD, _, _, _}, line, _), do: ParseError.fail(:invalid_xml, line, "DOCTYPE")
  defp handle(_, _, s), do: s

  defp whitespace?([]), do: true
  defp whitespace?(pieces), do: Enum.all?(pieces, &(String.trim(&1) == ""))

  defp start(%{collection: true} = s, nil, "ndm", _, _), do: s

  defp start(s, parent, tag, attrs, line) when parent in [nil, "ndm"] do
    unless Map.has_key?(@types, tag) and parent == "ndm" == s.collection,
      do: ParseError.fail(:unsupported_message, line, tag)

    unless attrs["id"] == "CCSDS_#{String.upcase(tag)}_VERS",
      do: ParseError.fail(:invalid_value, line, "id")

    %{s | builder: Builder.new(@types[tag], attrs["version"], line), seen: MapSet.new()}
  end

  defp start(s, parent, tag, _, line)
       when is_map_key(@types, parent) and tag in ["header", "body"] do
    if tag in s.seen or (tag == "body" and "header" not in s.seen),
      do: ParseError.fail(:unexpected_block, line, tag)

    %{s | seen: MapSet.put(s.seen, tag)}
  end

  defp start(s, "body", "segment", _, line) do
    if "segment" in s.seen and s.builder.type != :oem,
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
      if tag == "metadata" and s.builder.type == :oem,
        do: Builder.start_meta(s.builder, line),
        else: s.builder

    %{s | builder: b, seen: MapSet.put(s.seen, tag)}
  end

  defp start(s, "data", "COMMENT", _, _), do: s

  defp start(s, "data", tag, _, line) when is_map_key(@groups, tag) do
    group = @groups[tag]

    unless group in Fields.blocks(s.builder.type) and group not in [:header, :metadata],
      do: ParseError.fail(:unexpected_block, line, tag)

    repeated = group == :maneuver or (s.builder.type == :oem and group in [:state, :covariance])
    if group in s.wrappers and not repeated, do: ParseError.fail(:unexpected_block, line, tag)

    if group == :state and :covariance in s.wrappers,
      do: ParseError.fail(:unexpected_block, line, tag)

    b =
      if s.builder.type == :oem and group == :covariance do
        Builder.start_cov(
          %{s.builder | mode: if(s.builder.mode == :after_cov, do: :data, else: s.builder.mode)},
          line
        )
      else
        s.builder
      end

    %{s | builder: b, row: %{}, wrappers: MapSet.put(s.wrappers, group)}
  end

  defp start(s, parent, tag, _, line) when is_map_key(@groups, parent) do
    group = @groups[parent]

    unless tag == "COMMENT" or tag in Fields.keys(s.builder.type, group) or
             {group, tag} == {:user, "USER_DEFINED"},
           do: ParseError.fail(:unknown_keyword, line, tag)

    s
  end

  defp start(_, _, tag, _, line), do: ParseError.fail(:unexpected_block, line, tag)

  defp stop(s, _, tag, _, line) when is_map_key(@types, tag) do
    unless Enum.all?(~w(header body segment metadata data), &MapSet.member?(s.seen, &1)),
      do: ParseError.fail(:missing_keyword, line, "segment")

    msg = Builder.finish(s.builder, line)
    %{s | messages: [msg | s.messages], builder: nil}
  end

  defp stop(s, _, "COMMENT", value, _), do: %{s | builder: Builder.comment(s.builder, value)}

  defp stop(%{builder: %{type: :oem}} = s, "segment", "metadata", _, line),
    do: %{s | builder: Builder.stop_meta(s.builder, line)}

  defp stop(%{builder: %{type: :oem}} = s, "data", "covarianceMatrix", _, line),
    do: %{s | builder: Builder.stop_cov(s.builder, line)}

  defp stop(%{builder: %{type: :oem}} = s, "data", "stateVector", _, line) do
    keys = Fields.keys(:opm, :state)
    acc = ~w(X_DDOT Y_DDOT Z_DDOT)
    keys = if Enum.any?(acc, &Map.has_key?(s.row, &1)), do: keys ++ acc, else: keys
    Builder.require_fields(s.row, keys, line)

    %{
      s
      | builder:
          Builder.sample(
            s.builder,
            s.row["EPOCH"],
            Enum.map(tl(keys), &Map.fetch!(s.row, &1)),
            line
          )
    }
  end

  defp stop(s, _, tag, _, _)
       when tag in ["body", "segment", "data", "ndm"] or is_map_key(@groups, tag), do: s

  defp stop(%{builder: %{type: :oem}} = s, "stateVector", key, val, line) do
    if Map.has_key?(s.row, key), do: ParseError.fail(:duplicate_keyword, line, key)
    n = Fields.value(key, val, s.attr["units"], line, s.builder.version)
    %{s | row: Map.put(s.row, key, n)}
  end

  defp stop(s, parent, tag, val, line) do
    key = if tag == "USER_DEFINED", do: "USER_DEFINED_" <> (s.attr["parameter"] || ""), else: tag
    %{s | builder: Builder.put(s.builder, key, val, s.attr["units"], line, @groups[parent])}
  end
end
