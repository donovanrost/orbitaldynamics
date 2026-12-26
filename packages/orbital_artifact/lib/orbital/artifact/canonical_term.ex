defmodule Orbital.Artifact.CanonicalTerm do
  @moduledoc """
  Portable, type-preserving orbital.term.v1 encoding. Structs are maps including
  their module atom. Map keys are ordered by their encoded bytes. Error paths
  contain map keys and zero-based sequence indexes, starting at the root.
  """

  alias Orbital.Artifact.Encoding

  @type error :: {:error, {:unsupported_term, list(), atom()}}

  @doc "Encode a value without the digest domain prefix."
  @spec encode(term()) :: {:ok, binary()} | error()
  def encode(value), do: convert(value, &IO.iodata_to_binary/1)

  @doc "Compute the domain-separated SHA-256 digest as lowercase hex."
  @spec digest(term()) :: {:ok, String.t()} | error()
  def digest(value), do: convert(value, &hash/1)

  defp hash(bytes), do: Encoding.sha256_hex(["orbital.term.v1\0", bytes])

  @doc "Frame a list of already encoded values, without copying their bytes."
  def encoded_list(elements), do: [<<?l, length(elements)::64>>, elements]

  @doc """
  Digest a map whose values have already been encoded. Only pass trusted
  output of encode/1 or encoded_list/1 as values. Keys are ordinary terms.
  """
  def digest_encoded_map(map) when is_map(map) do
    {:ok, hash(map_bytes(map, [], fn bytes, _ -> bytes end))}
  catch
    {:unsupported_term, _, _} = reason -> {:error, reason}
  end

  defp convert(value, finish) do
    {:ok, finish.(wire(value, []))}
  catch
    {:unsupported_term, _, _} = reason -> {:error, reason}
  end

  defp wire(n, _) when is_integer(n) do
    bytes = :binary.encode_unsigned(abs(n))
    sign = if n < 0, do: 1, else: 0
    <<?i, sign, byte_size(bytes)::64, bytes::binary>>
  end

  defp wire(f, _) when is_float(f), do: <<?f, f::float-64>>
  defp wire(b, _) when is_binary(b), do: [<<?b, byte_size(b)::64>>, b]

  defp wire(a, _) when is_atom(a) do
    name = Atom.to_string(a)
    <<?a, byte_size(name)::64, name::binary>>
  end

  defp wire(m, path) when is_map(m), do: map_bytes(m, path, &wire/2)

  defp wire(t, path) when is_tuple(t),
    do: [<<?t, tuple_size(t)::64>>, elements(Tuple.to_list(t), path, 0)]

  defp wire(l, path) when is_list(l) and length(l) >= 0,
    do: [<<?l, length(l)::64>>, elements(l, path, 0)]

  defp wire(value, path) do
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

  defp map_bytes(m, path, encode_value) do
    entries =
      :maps.fold(
        fn key, value, acc ->
          encoded = wire(key, [:map_key | path]) |> IO.iodata_to_binary()
          [{encoded, value, key} | acc]
        end,
        [],
        m
      )

    [
      <<?m, map_size(m)::64>>,
      for {encoded, value, key} <- Enum.sort(entries) do
        [encoded, encode_value.(value, [key | path])]
      end
    ]
  end

  defp elements([], _, _), do: []

  defp elements([head | tail], path, i),
    do: [wire(head, [i | path]) | elements(tail, path, i + 1)]
end
