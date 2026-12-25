defmodule Orbital.Ccsds.Cdm.Writer do
  @moduledoc false
  alias Orbital.Ccsds.{Header, Ndm, Number, ParseError}
  alias Orbital.Ccsds.Cdm.{Covariance, Fields, Object, Rules, Value, Xml}
  import Orbital.Ccsds.Syntax.Writer

  def write(msg, opts, mode \\ :document)

  def write(%{header: %Header{version: v} = h, objects: {a, b}} = msg, opts, mode) do
    f = Keyword.get(opts, :format, :kvn)

    unless f in [:xml, :kvn] and Keyword.drop(opts, [:format, :version]) == [],
      do: ParseError.fail(:invalid_option, nil, "format")

    unless v in ["1.0", "2.0"] and Keyword.get(opts, :version, v) == v,
      do: ParseError.fail(:unsupported_version, nil, "CCSDS_CDM_VERS")

    header =
      Ndm.Fields.header_fields(h)
      |> Map.put("MESSAGE_FOR", h.message_for)
      |> Map.reject(fn {_, x} -> is_nil(x) end)

    head = [comments(h.comments, f), fields(header, :header, v, f)]
    relative = fields(msg.relative, :relative, v, f)
    Rules.relative!(msg.relative, v, nil)
    r = block(f, "relativeMetadataData", comments(msg.relative_comments, f), relative)
    first = object(a, "OBJECT1", v, f)
    second = object(b, "OBJECT2", v, f)
    Rules.frames!(a, b, nil)
    user = user(msg.user_defined, msg.user_comments, v, f)

    Ndm.Envelope.write(:cdm, v, f, head, [r, first, second, user], mode)
  end

  def write(_, _, _), do: invalid("cdm")

  defp object(%Object{comments: c, metadata: m, additional: extra} = obj, id, v, f)
       when is_map(c) and is_map(m) and is_map(extra) do
    wrappers = Xml.wrappers(v)

    unless Map.keys(c) -- [:metadata, :data | Keyword.keys(wrappers)] == [],
      do: ParseError.fail(:unexpected_comment, nil, "COMMENT")

    meta = fields(m, :metadata, v, f)
    if m["OBJECT"] != id, do: invalid("OBJECT")
    Rules.object!(m, extra, v, nil)
    alt = obj.alt_covariance

    type = alternate(m, alt)

    if v == "1.0" and obj.covariance_metadata != %{}, do: invalid("additionalCovariance")

    # Only additionalCovariance can be empty after the last required field.
    # A pending KVN comment would otherwise migrate to OBJECT2 or user data.
    if f == :kvn and c[:covariance_metadata] not in [nil, []] and obj.covariance_metadata == %{},
      do: ParseError.fail(:unexpected_comment, nil, "COMMENT")

    parts =
      Enum.map(wrappers, fn {key, tag} ->
        content =
          case key do
            :state ->
              packed(obj.state, 6, Fields.specs(v, key), f)

            :rtn ->
              matrix(obj.covariance, "RTN", v, key, f)

            :xyz when type == "XYZ" ->
              matrix(alt, alt.frame, v, key, f)

            :sigma when type == "CSIG3EIGVEC3" ->
              fields(%{"CSIG3EIGVEC3" => alt.values}, key, v, f)

            k when k in [:xyz, :sigma] ->
              if c[k] != nil, do: invalid(tag)
              []

            _ ->
              fields(Map.fetch!(obj, key), key, v, f)
          end

        block(f, tag, comments(Map.get(c, key, []), f), content)
      end)

    body = [
      block(f, "metadata", comments(Map.get(c, :metadata, []), f), meta),
      block(f, "data", comments(Map.get(c, :data, []), f), parts)
    ]

    if f == :xml, do: wrap("segment", body), else: body
  end

  defp object(_, id, _, _), do: invalid(id)

  defp alternate(metadata, nil) do
    if Rules.alternate!(metadata, false, false, nil), do: invalid("ALT_COV_TYPE")
  end

  defp alternate(metadata, %Covariance{kind: kind, frame: frame})
       when kind in [:lower_triangular, :sigma_eigenvectors] do
    type = Rules.alternate!(metadata, kind == :lower_triangular, kind == :sigma_eigenvectors, nil)
    if frame != metadata["ALT_COV_REF_FRAME"], do: invalid("ALT_COV_REF_FRAME")
    type
  end

  defp alternate(_, _), do: invalid("ALT_COV_TYPE")

  defp matrix(%Covariance{kind: :lower_triangular, frame: frame, values: t}, frame, v, k, f)
       when is_tuple(t) do
    unless Rules.matrix_size?(tuple_size(t)), do: ParseError.fail(:incomplete_covariance, nil, k)
    packed(t, tuple_size(t), Fields.specs(v, k), f)
  end

  defp matrix(_, _, _, k, _), do: invalid(k)

  defp packed(t, n, specs, f) when tuple_size(t) == n do
    Enum.zip_with(Enum.take(specs, n), Tuple.to_list(t), fn {k, _, u}, x ->
      entry(f, k, number(x, k), u)
    end)
  end

  defp packed(_, _, _, _), do: invalid("stateVector")

  defp fields(data, k, v, f) when is_map(data) do
    Ndm.Fields.require_fields(data, Fields.required(v, k), nil)

    Enum.each(Map.keys(data), fn key ->
      unless is_binary(key) and match?({^k, _, _, _}, Fields.lookup(v, key, k)),
        do:
          ParseError.fail(:unknown_keyword, nil, if(is_binary(key), do: key, else: inspect(key)))
    end)

    specs = Fields.specs(v, k)

    if k == :relative and f == :xml and Enum.any?(Xml.relative_vector(), &Map.has_key?(data, &1)) do
      vector = Xml.relative_vector()
      Ndm.Fields.require_fields(data, vector, nil)
      {before, rest} = Enum.split_while(specs, &(elem(&1, 0) != hd(vector)))
      {inside, after_vector} = Enum.split(rest, length(vector))

      [
        entries(before, data, v, f),
        wrap("relativeStateVector", entries(inside, data, v, f)),
        entries(after_vector, data, v, f)
      ]
    else
      entries(specs, data, v, f)
    end
  end

  defp fields(_, k, _, _), do: invalid(k)

  defp entries(specs, data, v, f) do
    for {key, kind, unit} <- specs, Map.has_key?(data, key) do
      value = value(kind, data[key], key, v, data, f)
      entry(f, key, value, unit)
    end
  end

  defp value(kind, x, k, v, data, f) when kind in [:epoch, :text] do
    text!(x, k, f)

    if Orbital.Ccsds.Syntax.Whitespace.trim(x) != x or Value.parse(kind, x, k, v, data, nil) != x,
      do: invalid(k)

    if f == :xml, do: escape(x), else: x
  end

  defp value(:integer, x, k, _, _, _), do: Integer.to_string(Value.integer!(x, k, nil))
  defp value(:number, x, k, _, _, _) when is_number(x), do: number(Value.number!(x, k, nil), k)

  defp value(:probability, x, k, _, _, _) when is_number(x),
    do: number(Value.probability!(x, k, nil), k)

  defp value(:probabilities, x, k, v, data, f) do
    case data["COLLISION_PERCENTILE"] do
      nil ->
        value(:probability, x, k, v, data, f)

      t when tuple_size(t) == tuple_size(x) ->
        Enum.map_intersperse(Tuple.to_list(x), " ", &value(:probability, &1, k, v, data, f))

      _ ->
        invalid(k)
    end
  end

  defp value(:percentiles, x, k, _, _, _) when tuple_size(x) > 0,
    do:
      Enum.map_intersperse(
        Tuple.to_list(x),
        " ",
        &Integer.to_string(Value.percentile!(&1, k, nil))
      )

  defp value(kind, x, k, _, _, _)
       when (kind == :vector3 and tuple_size(x) == 3) or
              (kind == :vector12 and tuple_size(x) == 12),
       do: Enum.map_intersperse(Tuple.to_list(x), " ", &number(&1, k))

  defp value(_, _, k, _, _, _), do: invalid(k)

  defp number(x, _) when is_float(x) or x in -9_007_199_254_740_991..9_007_199_254_740_991,
    do: Number.format(x)

  defp number(_, k), do: invalid(k)

  defp user([], [], _, _), do: []

  defp user(items, c, "2.0" = v, f) when is_list(items) do
    if f == :kvn and items == [], do: ParseError.fail(:unexpected_comment, nil, "COMMENT")

    {entries, _} =
      Enum.map_reduce(items, MapSet.new(), fn
        {name, x}, seen ->
          Rules.user!(v, 1, name, nil)
          if MapSet.member?(seen, name), do: ParseError.fail(:duplicate_keyword, nil, name)
          text!(x, name, f)
          if Orbital.Ccsds.Syntax.Whitespace.trim(x) != x, do: invalid(name)

          wire =
            if f == :kvn,
              do: line(["USER_DEFINED_", name, " = ", x]),
              else: ["<USER_DEFINED parameter=\"", name, "\">", escape(x), "</USER_DEFINED>\n"]

          {wire, MapSet.put(seen, name)}

        _, _ ->
          invalid("USER_DEFINED")
      end)

    block(f, "userDefinedParameters", comments(c, f), entries)
  end

  defp user(_, _, _, _), do: invalid("USER_DEFINED")

  defp comments(list, f) when is_list(list) do
    Enum.map(list, fn t ->
      text!(t, "COMMENT", f)
      if f == :xml, do: wrap_text("COMMENT", escape(t)), else: line(["COMMENT ", t])
    end)
  end

  defp comments(_, _), do: invalid("COMMENT")
  defp block(_, _, [], []), do: []
  defp block(:xml, tag, c, data), do: wrap(tag, [c, data])
  defp block(:kvn, _, c, data), do: [c, data]
  # Text has already passed the printable ASCII check. Keep vector and
  # unit fragments as iodata and count their bytes without flattening.
  defp line(data) do
    if IO.iodata_length(data) > 254, do: ParseError.fail(:invalid_line, nil, "KVN")
    [data, "\n"]
  end

  defp entry(:kvn, k, x, u), do: line([k, " = ", x, if(u, do: [" [", u, "]"], else: [])])
  defp entry(:xml, k, x, nil), do: wrap_text(k, x)
  defp entry(:xml, k, x, u), do: ["<", k, " units=\"", u, "\">", x, "</", k, ">\n"]
  defp wrap_text(k, x), do: ["<", k, ">", x, "</", k, ">\n"]
  defp invalid(k), do: ParseError.fail(:invalid_value, nil, k)
end
