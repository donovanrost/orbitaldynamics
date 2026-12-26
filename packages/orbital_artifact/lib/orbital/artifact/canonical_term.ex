defmodule Orbital.Artifact.CanonicalTerm do
  @moduledoc """
  Portable, type-preserving orbital.term.v1 encoding. Structs are maps including
  their module atom. Map keys are ordered by their encoded bytes. Error paths
  contain map keys and zero-based sequence indexes, starting at the root.
  """

  alias Orbital.Artifact.Encoding

  @domain "orbital.term.v1\0"
  @type error :: {:error, {:unsupported_term, list(), atom()}}

  @doc "Encode a value without the digest domain prefix."
  @spec encode(term()) :: {:ok, binary()} | error()
  def encode(value), do: convert(value, &Function.identity/1)

  @doc "Compute the domain-separated SHA-256 digest as lowercase hex."
  @spec digest(term()) :: {:ok, String.t()} | error()
  def digest(value), do: convert(value, &hash/1)

  @doc "Encode a supported term, raising ArgumentError with the failing path otherwise."
  def encode!(value), do: unwrap(encode(value))

  @doc "Digest a supported term, raising ArgumentError with the failing path otherwise."
  def digest!(value), do: unwrap(digest(value))

  @doc "Leading hexadecimal digits for scoped identifiers, never for integrity checks."
  def prefix!(value, digits) when digits in 1..64, do: binary_part(digest!(value), 0, digits)

  @doc "Hash large reports incrementally, retaining sorted keys and one row at a time."
  def stream_digest!(value) do
    :crypto.hash_init(:sha256)
    |> :crypto.hash_update(@domain)
    |> stream(value, [])
    |> :crypto.hash_final()
    |> Base.encode16(case: :lower)
  catch
    {:unsupported_term, _, _} = error -> unwrap({:error, error})
  end

  defp stream(ctx, m, path) when is_map(m) do
    ctx = :crypto.hash_update(ctx, <<?m, map_size(m)::64>>)

    Enum.reduce(ordered_entries(m, path), ctx, fn {encoded, value, key}, acc ->
      stream(:crypto.hash_update(acc, encoded), value, [key | path])
    end)
  end

  defp stream(ctx, rows, path) when is_list(rows) and length(rows) >= 0 do
    ctx = :crypto.hash_update(ctx, <<?l, length(rows)::64>>)
    stream_rows(rows, ctx, path, 0)
  end

  defp stream(ctx, term, path), do: :crypto.hash_update(ctx, wire(term, path))
  defp stream_rows([], ctx, _, _), do: ctx

  defp stream_rows([row | rest], ctx, path, i),
    do: stream_rows(rest, :crypto.hash_update(ctx, wire(row, [i | path])), path, i + 1)

  defp unwrap({:ok, result}), do: result

  defp unwrap({:error, {:unsupported_term, path, kind}}),
    do: raise(ArgumentError, "unsupported term #{kind} at #{inspect(path)}")

  defp hash(bytes), do: Encoding.sha256_hex([@domain, bytes])

  @doc "Frame a list of already encoded values, without copying their bytes."
  def encoded_list(elements), do: [<<?l, length(elements)::64>>, elements]

  @doc """
  Digest a map whose values have already been encoded. Only pass trusted
  output of encode/1 or encoded_list/1 as values. Keys are ordinary terms.
  """
  def digest_encoded_map(map) when is_map(map) do
    {:ok,
     hash([
       <<?m, map_size(map)::64>>,
       for({key, bytes, _} <- ordered_entries(map, []), do: [key, bytes])
     ])}
  catch
    {:unsupported_term, _, _} = reason -> {:error, reason}
  end

  defp convert(value, finish) do
    {:ok, finish.(wire(value, []))}
  catch
    {:unsupported_term, _, _} = reason -> {:error, reason}
  end

  # Append into one growing binary. Only map keys need independent buffers for sorting.
  defp wire(value, path), do: append(<<>>, value, path)

  defp append(acc, n, _) when is_integer(n) do
    bytes = :binary.encode_unsigned(abs(n))
    sign = if n < 0, do: 1, else: 0
    <<acc::binary, ?i, sign, byte_size(bytes)::64, bytes::binary>>
  end

  defp append(acc, f, _) when is_float(f), do: <<acc::binary, ?f, f::float>>
  defp append(acc, b, _) when is_binary(b), do: <<acc::binary, ?b, byte_size(b)::64, b::binary>>

  defp append(acc, a, _) when is_atom(a) do
    name = Atom.to_string(a)
    <<acc::binary, ?a, byte_size(name)::64, name::binary>>
  end

  defp append(acc, m, path) when is_map(m) do
    entries(<<acc::binary, ?m, map_size(m)::64>>, ordered_entries(m, path), path)
  end

  defp append(acc, t, path) when is_tuple(t),
    do: tuple(<<acc::binary, ?t, tuple_size(t)::64>>, t, path, 0)

  defp append(acc, l, path) when is_list(l) and length(l) >= 0,
    do: elements(<<acc::binary, ?l, length(l)::64>>, l, path, 0)

  defp append(_, value, path) do
    kind =
      cond do
        is_pid(value) -> :pid
        is_reference(value) -> :reference
        is_port(value) -> :port
        is_function(value) -> :function
        is_bitstring(value) -> :bitstring
        is_list(value) -> :improper_list
      end

    throw({:unsupported_term, Enum.reverse(path), kind})
  end

  defp ordered_entries(m, path) do
    :maps.fold(
      fn key, value, acc ->
        encoded =
          case key do
            b when is_binary(b) -> <<?b, byte_size(b)::64, b::binary>>
            _ -> wire(key, [:map_key | path])
          end

        [{encoded, value, key} | acc]
      end,
      [],
      m
    )
    |> then(&:lists.keysort(1, &1))
  end

  defp entries(acc, [], _), do: acc

  defp entries(acc, [{encoded, value, key} | tail], path),
    do: entries(append(<<acc::binary, encoded::binary>>, value, [key | path]), tail, path)

  defp tuple(acc, t, _, i) when i == tuple_size(t), do: acc
  defp tuple(acc, t, path, i), do: tuple(append(acc, elem(t, i), [i | path]), t, path, i + 1)

  defp elements(acc, [], _, _), do: acc

  defp elements(acc, [f | rest], path, i) when is_float(f),
    do: elements(<<acc::binary, ?f, f::float>>, rest, path, i + 1)

  defp elements(acc, [head | tail], path, i),
    do: elements(append(acc, head, [i | path]), tail, path, i + 1)
end
