defmodule Orbital.Ccsds.Ndm.Xml do
  @moduledoc false
  alias Orbital.Ccsds.ParseError
  @xmlns ["", "urn:ccsds:schema:ndmxml"]

  def decode(bytes, collection, families, init \\ nil, convert \\ &Function.identity/1) do
    state = new(collection, families, init, [], fn msg, acc -> [convert.(msg) | acc] end)
    result = scan(bytes, state)

    case {collection, Enum.reverse(result.messages)} do
      {true, messages} ->
        %Orbital.Ccsds.Ndm{
          messages: messages,
          message_id: result.message_id,
          comments: Enum.reverse(result.comments)
        }

      {false, [message]} ->
        message

      _ ->
        ParseError.fail(:unsupported_message, nil, "root")
    end
  end

  def reduce(bytes, collection, families, init, acc, fun) do
    state = new(collection, families, init, acc, fun)

    scan(bytes, state).messages
  end

  defp scan(bytes, %{families: families} = state) do
    shortcut =
      case families["oem"] do
        {:oem, module} when state.collection == true ->
          fn ns, tag, bytes, line, s ->
            try do
              module.shortcut(ns, tag, bytes, line, s)
            rescue
              e in ParseError -> raise ParseError.member(e, s.member)
            end
          end

        {:oem, module} ->
          &module.shortcut/5

        nil ->
          nil
      end

    handler = if state.collection == true, do: &collection_event/3, else: &handle/3
    result = Orbital.Ccsds.Syntax.Xml.reduce(bytes, state, handler, shortcut)
    unless result.started, do: ParseError.fail(:unsupported_message, nil, "root")
    result
  end

  defp collection_event(event, line, s) do
    handle(event, line, s)
  rescue
    e in ParseError ->
      if s.family || (s.stack == ["ndm"] and e.keyword not in ["MESSAGE_ID", "COMMENT", "ndm"]),
        do: raise(ParseError.member(e, s.member)),
        else: reraise(e, __STACKTRACE__)
  end

  def new(collection, families, init, acc, fun) do
    %{
      collection: collection,
      member: 1,
      message_id: nil,
      comments: [],
      index: nil,
      families: families,
      init: init,
      family: nil,
      stack: [],
      messages: acc,
      emit: fun,
      started: false,
      builder: nil,
      attr: %{},
      row: %{},
      wrappers: MapSet.new(),
      seen: MapSet.new()
    }
  end

  def handle({:start, ns, tag, attrs}, line, s), do: enter(s, ns, tag, attrs, line)

  def handle(
        {:leaf, ns, tag, attrs, raw, _},
        line,
        %{stack: ["stateVector" | _], builder: %{type: :oem}} = s
      )
      when ns in @xmlns and tag != "COMMENT" do
    unit =
      case attrs do
        [] -> nil
        [{{"", "units"}, unit}] -> unit
        _ -> attributes(attrs, tag, "stateVector", s, line)["units"]
      end

    s.family.state_field(s, tag, Orbital.Ccsds.Syntax.Whitespace.trim(raw), unit, line)
  end

  def handle({:leaf, ns, tag, attrs, raw, close}, line, s) do
    s = enter(s, ns, tag, attrs, line)

    text =
      if (tag == "COMMENT" and s.builder != nil and s.builder.type in [:apm, :aem, :cdm]) or
           (tag in ["COMMENT", "MESSAGE_ID"] and s.stack == [tag, "ndm"]),
         do: raw,
         else: Orbital.Ccsds.Syntax.Whitespace.trim(raw)

    container =
      tag in ["ndm", "body", "data", "segment"] or
        (s.family && s.family.container?(tag)) == true or Map.has_key?(s.families, tag)

    if container and text != "", do: ParseError.fail(:unexpected_text, line, tag)
    leave(s, text, if(container, do: close, else: line))
  end

  def handle({:text, text}, line, s) do
    if Orbital.Ccsds.Syntax.Whitespace.trim(text) != "",
      do: ParseError.fail(:unexpected_text, line, hd(s.stack))

    s
  end

  def handle(:end, line, s), do: leave(s, "", line)

  defp leave(%{stack: [tag | rest]} = s, text, line) do
    s = stop(s, List.first(rest), tag, text, line)
    %{s | stack: rest}
  rescue
    e in ParseError -> raise ParseError.locate(e, s)
  end

  defp enter(s, ns, tag, attrs, line) do
    unless ns in @xmlns, do: ParseError.fail(:unexpected_namespace, line, tag)
    parent = List.first(s.stack)

    if parent == "ndm" and tag not in ["COMMENT", "MESSAGE_ID"] and
         not is_map_key(s.families, tag),
       do: ParseError.fail(:unsupported_message, line, tag)

    attrs = attributes(attrs, tag, parent, s, line)
    s = start(s, parent, tag, attrs, line)
    %{s | stack: [tag | s.stack], attr: attrs}
  end

  defp attributes([], _, _, _, _), do: %{}

  defp attributes(attrs, tag, parent, s, line) do
    Map.new(attrs, fn {{uri, key}, value} ->
      allowed =
        case {uri, tag} do
          {"http://www.w3.org/2001/XMLSchema-instance", root}
          when root == "ndm" or is_map_key(s.families, root) ->
            key in ["schemaLocation", "noNamespaceSchemaLocation"]

          {"", root} when is_map_key(s.families, root) ->
            key in ["id", "version"]

          {"", _} ->
            s.family && s.family.attribute?(tag, key, parent)

          _ ->
            false
        end

      unless allowed, do: ParseError.fail(:unexpected_attribute, line, key)
      {key, value}
    end)
  end

  defp start(%{collection: :auto} = s, nil, "ndm", _, _), do: %{s | collection: true}
  defp start(%{collection: true} = s, nil, "ndm", _, _), do: s

  defp start(%{started: false} = s, "ndm", "COMMENT", _, _), do: s

  defp start(%{started: false, message_id: nil, comments: []} = s, "ndm", "MESSAGE_ID", _, _),
    do: s

  defp start(_, "ndm", tag, _, line) when tag in ["MESSAGE_ID", "COMMENT"],
    do: ParseError.fail(:unexpected_order, line, tag)

  defp start(s, parent, tag, attrs, line) when parent in [nil, "ndm"] do
    unless Map.has_key?(s.families, tag) and parent == "ndm" == (s.collection == true),
      do: ParseError.fail(:unsupported_message, line, tag)

    unless attrs["id"] == "CCSDS_#{String.upcase(tag)}_VERS",
      do: ParseError.fail(:invalid_value, line, "id")

    {type, family} = Map.fetch!(s.families, tag)
    builder = family.new(type, attrs["version"], line)
    builder = if s.init, do: s.init.(builder), else: builder
    %{s | family: family, builder: builder, seen: MapSet.new(), index: nil}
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
      | index: if(s.builder.type == :tdm, do: (s.index || -1) + 1),
        wrappers: MapSet.new(),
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

    %{
      s
      | messages: s.emit.(msg, s.messages),
        started: true,
        member: s.member + 1,
        builder: nil,
        family: nil
    }
  end

  defp stop(s, "body", "segment", _, line) do
    unless "data" in s.seen, do: ParseError.fail(:missing_keyword, line, "data")
    s
  end

  defp stop(s, "ndm", "COMMENT", text, _), do: %{s | comments: [text | s.comments]}
  defp stop(s, "ndm", "MESSAGE_ID", text, _), do: %{s | message_id: text}
  defp stop(s, _, "ndm", _, _), do: s
  defp stop(s, parent, tag, val, line), do: s.family.stop(s, parent, tag, val, line)
end
