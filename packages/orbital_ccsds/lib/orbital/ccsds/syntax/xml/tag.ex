defmodule Orbital.Ccsds.Syntax.Xml.Tag do
  @moduledoc false
  import Orbital.Ccsds.Syntax.Xml.Lexical
  @xml "http://www.w3.org/XML/1998/namespace"
  @xmlns "http://www.w3.org/2000/xmlns/"
  @limit 1_048_576

  def root, do: %{"" => "", "xml" => @xml}

  def open(bytes, line, ns) do
    {key, rest} = qname(bytes, line)

    min = byte_size(bytes) - @limit + 1

    {attrs, scope, empty, tail, next} = attributes(rest, line, ns, %{}, min, line)
    {uri, local} = resolve(key, scope, line)
    size = byte_size(bytes) - byte_size(rest)

    {binary_part(bytes, 0, size), uri, local, expand(attrs, scope, line), scope, empty, tail,
     next}
  end

  defp attributes(bytes, _, _, _, min, start) when byte_size(bytes) < min,
    do: invalid(start, "start tag")

  defp attributes(<<">", rest::binary>>, line, ns, attrs, min, start) do
    if byte_size(rest) < min, do: invalid(start, "start tag")
    {attrs, ns, false, rest, line}
  end

  defp attributes(<<"/>", rest::binary>>, line, ns, attrs, min, start) do
    if byte_size(rest) < min, do: invalid(start, "start tag")
    {attrs, ns, true, rest, line}
  end

  defp attributes(<<c, _::binary>> = bytes, line, ns, attrs, min, start) when c in [9, 10, 32] do
    case space(bytes, line) do
      {<<c, _::binary>> = rest, n} when c in [?/, ?>] ->
        attributes(rest, n, ns, attrs, min, start)

      {rest, n} ->
        if map_size(attrs) >= 256, do: invalid(start, "attributes")
        {key, rest} = qname(rest, n)
        if is_map_key(attrs, key), do: invalid(n)
        {rest, l} = space(rest, n)

        with <<"=", rest::binary>> <- rest,
             {<<q, rest::binary>>, l} when q in [?', ?"] <- space(rest, l) do
          {raw, tail, next} = take(rest, <<q>>, l)
          if byte_size(raw) > @limit, do: invalid(n, "attribute value")
          value = decode(raw, l, :attribute)

          ns =
            case key do
              "xmlns" -> bind(ns, "", value, n)
              {"xmlns", prefix} -> bind(ns, prefix, value, n)
              _ -> ns
            end

          attributes(tail, next, ns, Map.put(attrs, key, value), min, start)
        else
          _ -> invalid(l)
        end
    end
  end

  defp attributes(_, line, _, _, _, _), do: invalid(line)

  defp bind(_, p, v, line)
       when p == "xmlns" or v == @xmlns or p == "xml" != (v == @xml) or (p != "" and v == ""),
       do: invalid(line)

  defp bind(ns, p, v, _), do: Map.put(ns, p, v)

  defp resolve({p, key}, ns, line), do: {Map.get(ns, p) || invalid(line), key}
  defp resolve(key, ns, _), do: {Map.fetch!(ns, ""), key}

  defp expand(attrs, _, _) when map_size(attrs) == 0, do: []

  defp expand(attrs, ns, line) do
    :maps.fold(
      fn
        "xmlns", _, acc ->
          acc

        {"xmlns", _}, _, acc ->
          acc

        key, value, acc ->
          expanded = if is_tuple(key), do: resolve(key, ns, line), else: {"", key}
          if Map.has_key?(acc, expanded), do: invalid(line)
          Map.put(acc, expanded, value)
      end,
      %{},
      attrs
    )
    |> Map.to_list()
  end
end
