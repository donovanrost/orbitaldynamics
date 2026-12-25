defmodule Orbital.Ccsds.Oem.Xml do
  @moduledoc false
  alias Orbital.Ccsds.ParseError
  alias Orbital.Ccsds.{Oem.Builder, Odm.Fields, Number, Syntax.Xml}

  @groups Orbital.Ccsds.Odm.Xml.groups()

  defdelegate new(type, version, line), to: Builder
  defdelegate finish(builder, line), to: Builder
  def metadata(b, line), do: Builder.start_meta(b, line)

  defdelegate attribute?(tag, key, parent), to: Orbital.Ccsds.Odm.Xml
  defdelegate container?(tag), to: Orbital.Ccsds.Odm.Xml
  def start(s, "data", "COMMENT", _, _), do: s

  def start(s, "data", tag, _, line) when is_map_key(@groups, tag) do
    group = @groups[tag]

    unless group in Fields.blocks(s.builder.type) and group not in [:header, :metadata],
      do: ParseError.fail(:unexpected_block, line, tag)

    if group == :state and :covariance in s.wrappers,
      do: ParseError.fail(:unexpected_block, line, tag)

    b =
      if group == :covariance do
        Builder.xml_cov(s.builder, line)
      else
        s.builder
      end

    %{s | builder: b, row: %{}, wrappers: MapSet.put(s.wrappers, group)}
  end

  defdelegate start(s, parent, tag, attrs, line), to: Orbital.Ccsds.Odm.Xml

  def stop(s, _, "COMMENT", value, _), do: %{s | builder: Builder.comment(s.builder, value)}

  def stop(s, "segment", "metadata", _, line),
    do: %{s | builder: Builder.stop_meta(s.builder, line)}

  def stop(s, "data", "covarianceMatrix", _, line),
    do: %{s | builder: Builder.stop_cov(s.builder, line)}

  def stop(s, "data", "stateVector", _, line) do
    keys = Fields.keys(:opm, :state)
    acc = ~w(X_DDOT Y_DDOT Z_DDOT)
    keys = if Enum.any?(acc, &Map.has_key?(s.row, &1)), do: keys ++ acc, else: keys
    Orbital.Ccsds.Ndm.Fields.require_fields(s.row, keys, line)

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

  def stop(s, _, tag, _, _)
      when tag in ["body", "segment", "data", "ndm"] or is_map_key(@groups, tag), do: s

  def stop(s, "stateVector", key, val, line) do
    state_field(s, key, val, s.attr["units"], line)
  end

  def stop(s, parent, tag, val, line) do
    %{s | builder: Builder.put(s.builder, tag, val, s.attr["units"], line, @groups[parent])}
  end

  @state_keys Fields.keys(:oem, :state)
  def state_field(s, key, val, unit, line) when key in @state_keys do
    if Map.has_key?(s.row, key), do: ParseError.fail(:duplicate_keyword, line, key)
    n = Fields.value(key, val, unit, line, s.builder.version, :xml)
    %{s | row: Map.put(s.row, key, n)}
  end

  def state_field(_, key, _, _, line), do: ParseError.fail(:unknown_keyword, line, key)

  # Only commit a complete, canonical row. Irregular syntax and split rows
  # go through the ordinary XML grammar, including its error locations.
  def shortcut(
        ns,
        "stateVector",
        bytes,
        line,
        %{stack: ["data" | _], builder: %{type: :oem, mode: :data} = b} = s
      )
      when ns in ["", "urn:ccsds:schema:ndmxml"] do
    case scan(bytes) do
      {rest, n, tag, values} ->
        {rest, line + n, %{s | builder: Builder.sample(b, tag, values, line + n)}}

      _ ->
        nil
    end
  end

  def shortcut(_, _, _, _, _), do: nil

  defp scan(bytes) do
    with "<EPOCH>" <> tail <- Xml.next_line(bytes),
         {tag, "</EPOCH>" <> tail} <- split(tail),
         {x, tail} <- field("X", tail),
         {y, tail} <- field("Y", tail),
         {z, tail} <- field("Z", tail),
         {u, tail} <- field("X_DOT", tail),
         {v, tail} <- field("Y_DOT", tail),
         {w, tail} <- field("Z_DOT", tail) do
      case Xml.next_line(tail) do
        "</stateVector>" <> rest ->
          {rest, 8, tag, [x, y, z, u, v, w]}

        _ ->
          with {ax, tail} <- field("X_DDOT", tail),
               {ay, tail} <- field("Y_DDOT", tail),
               {az, tail} <- field("Z_DDOT", tail),
               "</stateVector>" <> rest <- Xml.next_line(tail) do
            {rest, 11, tag, [x, y, z, u, v, w, ax, ay, az]}
          end
      end
    end
  rescue
    ParseError -> nil
  end

  defp split(bytes), do: scan_text(bytes, bytes, 0)

  defp scan_text("<" <> _ = tail, bytes, n) when n > 0, do: {binary_part(bytes, 0, n), tail}

  defp scan_text(<<c, rest::binary>>, bytes, n)
       when n < 128 and (c in ?0..?: or c in [?+, ?-, ?., ?T, ?Z, ?e, ?E]),
       do: scan_text(rest, bytes, n + 1)

  defp scan_text(_, _, _), do: nil

  for key <- tl(@state_keys) do
    open = "<" <> key <> ">"
    units = "<" <> key <> " units=\"" <> Fields.unit(key) <> "\">"
    close = "</" <> key <> ">"

    defp field(unquote(key), bytes) do
      body =
        case Xml.next_line(bytes) do
          unquote(open) <> rest -> rest
          unquote(units) <> rest -> rest
          _ -> nil
        end

      with true <- is_binary(body), {text, unquote(close) <> rest} <- split(body) do
        {Number.xml(text, nil, unquote(key)), rest}
      else
        _ -> nil
      end
    end
  end
end
