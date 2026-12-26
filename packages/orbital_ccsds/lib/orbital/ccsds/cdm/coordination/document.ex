defmodule Orbital.Ccsds.Cdm.Coordination.Document do
  @moduledoc false
  alias Orbital.Ccsds.{ParseError, Syntax}
  alias Orbital.Ccsds.Cdm.{Coordination.Fields, Value}

  @namespaces ["", "urn:ccsds:schema:ndmxml"]
  @parents %{
    "tracssCdms" => [nil],
    "cdm" => [nil, "tracssCdms"],
    "header" => ["cdm"],
    "body" => ["cdm"],
    "relativeMetadataData" => ["body"],
    "relativeStateVector" => ["relativeMetadataData"],
    "segment" => ["body"],
    "metadata" => ["segment"],
    "data" => ["segment"],
    "odParameters" => ["data"],
    "additionalParameters" => ["data"],
    "physicalParameters" => ["data"],
    "stateVector" => ["data"],
    "covarianceMatrix" => ["data"],
    "userDefinedParameters" => ["body", "data"]
  }
  def decode(bytes, format) do
    initial = %{blocks: Fields.new(), n: 0, seen: %{}, stack: [], line: 1, user: false}

    s =
      case format do
        :kvn -> elem(Syntax.Kvn.reduce_ascii(bytes, initial, &kvn/3), 0)
        :xml -> Syntax.Xml.reduce(bytes, initial, &xml/3)
      end

    Fields.finish(s.blocks, format, s.line)
  end

  defp kvn({:field, "CCSDS_CDM_VERS" = k, v}, s, line) do
    if s.seen != %{}, do: multiple(line, k)
    field(s, k, v, nil, :kvn, nil, line)
  end

  defp kvn({:field, k, text}, s, line) do
    if s.seen == %{}, do: ParseError.fail(:missing_keyword, line, "CCSDS_CDM_VERS")
    s = if k == "OBJECT", do: segment(s, line), else: s

    {value, unit} =
      case {k, text} do
        {"USER_DEFINED_" <> _, _} ->
          {text, nil}

        {_, "[" <> tail} when byte_size(tail) > 1 ->
          case :binary.last(tail) do
            ?] -> {"", binary_part(tail, 0, byte_size(tail) - 1)}
            _ -> {text, nil}
          end

        _ ->
          Value.kvn_value(text, k, line)
      end

    field(s, k, value, unit, :kvn, nil, line)
  end

  defp kvn(_, _, line), do: ParseError.fail(:invalid_line, line, "KVN")

  defp xml({:start, ns, tag, attrs}, line, s) when ns in @namespaces do
    for {{uri, key}, _} <- attrs do
      allowed =
        tag == "cdm" and
          ((uri == "" and key in ["id", "version"]) or
             (uri == "http://www.w3.org/2001/XMLSchema-instance" and
                key in ["schemaLocation", "noNamespaceSchemaLocation"]))

      unless allowed, do: ParseError.fail(:invalid_attribute, line, key)
    end

    parent = List.first(s.stack)
    unless parent in Map.get(@parents, tag, []), do: ParseError.fail(:unexpected_block, line, tag)

    s =
      case tag do
        "cdm" ->
          if s.seen != %{}, do: multiple(line, tag)
          attrs = Map.new(attrs)

          if attrs[{"", "id"}] != "CCSDS_CDM_VERS",
            do: ParseError.fail(:invalid_value, line, "id")

          version = attrs[{"", "version"}]
          if version in [nil, ""], do: ParseError.fail(:missing_keyword, line, "version")
          field(s, "version", version, nil, :xml, nil, line)

        "segment" ->
          segment(s, line)

        _ ->
          s
      end

    %{s | stack: [tag | s.stack]}
  end

  defp xml(:end, _, s), do: %{s | stack: tl(s.stack)}

  defp xml({:text, v}, line, s) do
    if String.trim(v) != "", do: ParseError.fail(:invalid_xml, line, "XML")
    s
  end

  defp xml({:leaf, ns, "tracssCdms", [], text, _}, line, %{stack: []}) when ns in @namespaces do
    if String.trim(text) != "", do: ParseError.fail(:invalid_xml, line, "XML")
    ParseError.fail(:missing_message, line, "tracssCdms")
  end

  defp xml({:leaf, ns, "COMMENT", [], text, _}, _, %{stack: ["stateVector" | _]} = s)
       when ns in @namespaces do
    text = :binary.copy(text)
    obj = elem(s.blocks, s.n)
    comments = Map.get(obj, :comments, %{}) |> Map.update(:state, [text], &[text | &1])
    %{s | blocks: put_elem(s.blocks, s.n, Map.put(obj, :comments, comments))}
  end

  defp xml({:leaf, ns, k, attrs, text, _}, line, s) when ns in @namespaces do
    unit =
      case attrs do
        [] -> nil
        [{{"", "units"}, ""}] -> nil
        [{{"", "units"}, u}] -> u
        _ -> ParseError.fail(:invalid_attribute, line, k)
      end

    field(s, k, String.trim(text), unit, :xml, List.first(s.stack), line)
  end

  defp xml(_, line, _), do: ParseError.fail(:invalid_xml, line, "XML")

  defp segment(s, line) do
    if s.n == 2 or s.user, do: ParseError.fail(:unexpected_block, line, "OBJECT")
    %{s | n: s.n + 1}
  end

  defp field(s, k, v, u, f, parent, line) do
    name =
      cond do
        (k == "CCSDS_CDM_VERS" and f == :kvn) or (k == "version" and f == :xml and parent == nil) ->
          "TRACSS_CDM_VERS"

        String.starts_with?(k, "USER_DEFINED_") ->
          k

        k in ["TRACSS_CDM_VERS", "CORRELATION_ID"] or String.starts_with?(k, ["SAT1_", "SAT2_"]) ->
          ParseError.fail(:unknown_keyword, line, k)

        s.n == 0 ->
          k

        true ->
          "SAT#{s.n}_" <> k
      end

    {_, block, _, _, _} = spec = Fields.spec(name, line)
    if is_map_key(s.seen, name), do: ParseError.fail(:duplicate_keyword, line, k)

    if (block == :user and s.n != 2) or (s.user and block != :user),
      do: ParseError.fail(:unexpected_block, line, k)

    if f == :xml and block != :version and not placed?(parent, k, block),
      do: ParseError.fail(:unexpected_block, line, k)

    blocks = Fields.put(s.blocks, spec, k, v, u, f, line)
    %{s | blocks: blocks, seen: Map.put(s.seen, name, true), user: block == :user, line: line}
  rescue
    e in ParseError ->
      e = %{e | keyword: k, message: "#{e.reason} at line #{line} (#{k})"}

      if s.n in [1, 2] and not String.starts_with?(k, "USER_DEFINED_"),
        do: raise(ParseError.locate(e, %{index: s.n})),
        else: raise(e)
  end

  # The printed example uses these two containers instead of additionalParameters.
  defp placed?("physicalParameters", _, :additional), do: true
  defp placed?("covarianceMatrix", _, :covariance_metadata), do: true
  defp placed?(parent, k, block), do: Fields.section(k, block) == parent

  defp multiple(line, k) do
    ParseError.fail(:multiple_messages, line, k)
  rescue
    e in ParseError -> raise ParseError.member(e, 2)
  end
end
