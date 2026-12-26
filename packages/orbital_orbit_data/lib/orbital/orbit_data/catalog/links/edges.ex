defmodule Orbital.OrbitData.Catalog.Links.Edges do
  @moduledoc false
  alias Orbital.OrbitData.Catalog.{Identity, Index, Store}

  # Raw members are the provenance pool. Each accepted assertion has a byte
  # slice, its original record number and two signed row codes. Spans are sparse.
  defstruct members: {}, data: <<>>, count: 0, spans: %{}, errors: []
  @stride 28

  def read(snapshot, members, external) do
    members
    |> Enum.with_index()
    |> Enum.reduce(%__MODULE__{members: List.to_tuple(members)}, fn
      {{name, bytes}, i}, acc ->
        lines(bytes, 0, 0, {name, i, snapshot, external}, acc)
    end)
  end

  defp lines("", _, _, _, acc), do: acc

  defp lines(bytes, pos, record, {name, i, snapshot, external} = ctx, acc) do
    {line, rest} =
      case :binary.split(bytes, "\n") do
        [line] -> {line, ""}
        [line, rest] -> {line, rest}
      end

    size = byte_size(line)

    next =
      case decode(line) do
        {:ok, a, b, span} ->
          x = resolve(snapshot, a, external)
          y = resolve(snapshot, b, external)
          spans = if span, do: Map.put(acc.spans, acc.count, span), else: acc.spans

          data =
            <<acc.data::binary, i::32, record::32, pos::64, size::32, x::signed-32, y::signed-32>>

          %{acc | count: acc.count + 1, data: data, spans: spans}

        {:error, field} ->
          error = %{"member" => name, "record" => record, "line" => record + 1, "field" => field}
          %{acc | errors: [error | acc.errors]}
      end

    lines(rest, pos + size + 1, record + 1, ctx, next)
  end

  def record(edges, index) when is_integer(index) and index >= 0 and index < edges.count do
    offset = index * @stride

    <<_::binary-size(^offset), m::32, r::32, pos::64, size::32, a::signed-32, b::signed-32,
      _::binary>> = edges.data

    {name, bytes} = elem(edges.members, m)

    %{
      index: index,
      member: name,
      record: r,
      line: r + 1,
      assertion: :json.decode(binary_part(bytes, pos, size)),
      endpoints: {a, b}
    }
  end

  def endpoints(edges, i) do
    offset = i * @stride + 20
    <<_::binary-size(^offset), a::signed-32, b::signed-32, _::binary>> = edges.data
    {a, b}
  end

  def reduce(edges, acc, fun) do
    {_, out} =
      for <<_::160, a::signed-32, b::signed-32 <- edges.data>>, reduce: {0, acc} do
        {i, state} -> {i + 1, fun.(i, a, b, state)}
      end

    out
  end

  def rows(s, id) do
    primary = Index.lookup(s.primary, id, &Store.id(s.store, &1))

    case id do
      {"COSPAR", _} ->
        Enum.sort(primary ++ Index.lookup(s.aliases, id, &Store.alias_id(s.store, &1)))

      _ ->
        primary
    end
  end

  defp resolve(s, id, id), do: s.count

  defp resolve(s, id, _) do
    case rows(s, id) do
      [] -> -1
      [row] -> row
      _ -> -2
    end
  end

  def id(%{"namespace" => ns, "value" => value} = m) when map_size(m) == 2, do: {ns, value}
  def id(_), do: nil

  defp push(k, v, m) do
    if Map.has_key?(m, k), do: throw({:field, k})
    Map.put(m, k, v)
  end

  def decode(line) do
    callbacks = %{
      object_start: fn _ -> %{} end,
      object_push: &push/3,
      object_finish: fn m, acc -> {m, acc} end
    }

    {m, nil, ""} = :json.decode(line, nil, callbacks)

    check(
      is_map(m) and Map.keys(m) -- ~w(ids asserted_by asserted_on source valid) == [],
      "record"
    )

    check(match?([_, _], m["ids"]), "ids")
    [a, b] = m["ids"]
    left = endpoint(a, "ids[0]")
    right = endpoint(b, "ids[1]")
    for k <- ["asserted_by", "source"], do: check(is_binary(m[k]) and String.trim(m[k]) != "", k)
    date = m["asserted_on"]

    check(
      is_binary(date) and byte_size(date) == 10 and match?({:ok, _}, Date.from_iso8601(date)),
      "asserted_on"
    )

    {:ok, left, right, span(Map.get(m, "valid", %{}))}
  rescue
    _ -> {:error, "json"}
  catch
    {:field, k} -> {:error, k}
  end

  defp endpoint(m, k) do
    value = id(m)
    check(match?({:ok, _}, Identity.validate(value)), k)
    value
  end

  defp span(m) when m == %{}, do: nil

  defp span(m) do
    check(is_map(m) and Map.keys(m) -- ~w(from until) == [], "valid")
    a = bound(m["from"], "valid.from")
    b = bound(m["until"], "valid.until")
    check(is_nil(a) or is_nil(b) or a <= b, "valid")
    {a, b}
  end

  defp bound(v, _) when v in [:null, nil], do: nil

  defp bound(v, k) do
    with true <- is_binary(v) and String.ends_with?(v, "Z"),
         {:ok, t} <- Orbital.Ccsds.Epoch.to_tai(v) do
      {t.seconds, t.femtoseconds}
    else
      _ -> throw({:field, k})
    end
  end

  defp check(true, _), do: :ok
  defp check(false, k), do: throw({:field, k})
end
