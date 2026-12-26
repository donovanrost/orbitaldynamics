defmodule Orbital.Artifact.Encoding do
  @moduledoc """
  Shared helpers for turning in-memory values into JSON-safe, canonical artifact data.

  Every function is pure and domain-free. The module is the single home for the small
  helpers that report builders otherwise copy privately: key and value stringification,
  nil compaction, tolerant numeric parsing, stable-identifier checks, canonical JSON and
  SHA-256 digests.

  Semantics are the superset of the private copies they replace; each function documents
  the choices it makes.
  """

  # ---------------------------------------------------------------------------
  # Keys and scalars
  # ---------------------------------------------------------------------------

  @doc """
  Encodes a map key for JSON-shaped output.

  Atoms become strings; every other key (binaries, integers, ...) is returned unchanged.
  Use `key_string/1` when the result must always be a string.

      iex> Orbital.Artifact.Encoding.encode_key(:alpha)
      "alpha"
      iex> Orbital.Artifact.Encoding.encode_key(7)
      7
  """
  @spec encode_key(term()) :: term()
  def encode_key(key) when is_atom(key), do: Atom.to_string(key)
  def encode_key(key), do: key

  @doc """
  Encodes a map key as a string, whatever its type.

  Binaries pass through, atoms use `Atom.to_string/1`, and anything else (integers, tuples,
  ...) uses `inspect/1`, which equals `to_string/1` for integers and never raises.

      iex> Orbital.Artifact.Encoding.key_string(:alpha)
      "alpha"
      iex> Orbital.Artifact.Encoding.key_string(7)
      "7"
      iex> Orbital.Artifact.Encoding.key_string({1, 2})
      "{1, 2}"
  """
  @spec key_string(term()) :: String.t()
  def key_string(key) when is_binary(key), do: key
  def key_string(key) when is_atom(key), do: Atom.to_string(key)
  def key_string(key), do: inspect(key)

  @doc """
  Encodes one scalar for JSON-shaped output.

  `nil` and the `:null` atom (what `:json.decode/1` produces for JSON null) become `nil`,
  booleans pass through, other atoms become strings, and every other term is returned
  unchanged. Containers are not traversed; see `stringify_keys/1` and `encode_value/1`.

      iex> Orbital.Artifact.Encoding.encode_scalar(:null)
      nil
      iex> Orbital.Artifact.Encoding.encode_scalar(true)
      true
      iex> Orbital.Artifact.Encoding.encode_scalar(:ok)
      "ok"
      iex> Orbital.Artifact.Encoding.encode_scalar(1.5)
      1.5
  """
  @spec encode_scalar(term()) :: term()
  def encode_scalar(nil), do: nil
  def encode_scalar(:null), do: nil
  def encode_scalar(value) when is_boolean(value), do: value

  def encode_scalar(value) when is_atom(value),
    do: Orbital.Artifact.Identifier.name(value)

  def encode_scalar(value), do: value

  @doc """
  Renders a scalar as a deterministic identity fragment.

  Floats use six fixed decimals so that `1.0` and `1.0000001` build the same identity
  string; everything else uses `to_string/1`.

      iex> Orbital.Artifact.Encoding.identity_text(1.5)
      "1.500000"
      iex> Orbital.Artifact.Encoding.identity_text(:abc)
      "abc"
      iex> Orbital.Artifact.Encoding.identity_text(12)
      "12"
  """
  @spec identity_text(term()) :: String.t()
  def identity_text(value) when is_float(value), do: :erlang.float_to_binary(value, decimals: 6)
  def identity_text(value), do: to_string(value)

  # ---------------------------------------------------------------------------
  # Containers
  # ---------------------------------------------------------------------------

  @doc """
  Recursively stringifies map keys and atom values.

  - structs become plain maps (`Date`, `Time`, `NaiveDateTime` and `DateTime` become ISO 8601
    strings instead);
  - maps get `encode_key/1` keys and recursively encoded values;
  - lists are mapped element-wise;
  - scalars go through `encode_scalar/1`;
  - tuples and keyword lists are left as they are (use `encode_value/1` to convert them).

      iex> Orbital.Artifact.Encoding.stringify_keys(%{a: [%{b: :c}], d: nil})
      %{"a" => [%{"b" => "c"}], "d" => nil}
  """
  @spec stringify_keys(term()) :: term()
  def stringify_keys(term), do: stringify_keys(term, [])

  @doc """
  Like `stringify_keys/1`, with options.

  - `preserve_null: true` leaves `nil` and `:null` values as they are instead of mapping both
    to `nil`, for callers whose output is validated as JSON-safe (which accepts `:null`, not
    `nil`);
  - `keys_only: true` converts map keys only and leaves every scalar value (atoms included)
    untouched, for callers that validate value types themselves.

      iex> Orbital.Artifact.Encoding.stringify_keys(%{a: :null, b: nil, c: :d}, preserve_null: true)
      %{"a" => :null, "b" => nil, "c" => "d"}
      iex> Orbital.Artifact.Encoding.stringify_keys(%{a: :b}, keys_only: true)
      %{"a" => :b}
  """
  @spec stringify_keys(term(), keyword()) :: term()
  def stringify_keys(%Date{} = value, _opts), do: Date.to_iso8601(value)
  def stringify_keys(%Time{} = value, _opts), do: Time.to_iso8601(value)
  def stringify_keys(%NaiveDateTime{} = value, _opts), do: NaiveDateTime.to_iso8601(value)
  def stringify_keys(%DateTime{} = value, _opts), do: DateTime.to_iso8601(value)
  def stringify_keys(%_{} = struct, opts), do: struct |> Map.from_struct() |> stringify_keys(opts)

  def stringify_keys(%{} = map, opts) do
    Map.new(map, fn {key, value} -> {encode_key(key), stringify_keys(value, opts)} end)
  end

  def stringify_keys(values, opts) when is_list(values),
    do: Enum.map(values, &stringify_keys(&1, opts))

  def stringify_keys(value, opts) do
    cond do
      Keyword.get(opts, :keys_only, false) -> value
      value in [nil, :null] and Keyword.get(opts, :preserve_null, false) -> value
      true -> encode_scalar(value)
    end
  end

  @doc """
  Recursively converts a term into JSON-shaped data with string keys.

  Like `stringify_keys/1`, and additionally:

  - non-empty keyword lists become maps;
  - tuples become lists;
  - map keys always become strings (`key_string/1`).

      iex> Orbital.Artifact.Encoding.encode_value(%{a: {1, :b}, c: [d: 1]})
      %{"a" => [1, "b"], "c" => %{"d" => 1}}
  """
  @spec encode_value(term()) :: term()
  def encode_value(%Date{} = value), do: Date.to_iso8601(value)
  def encode_value(%Time{} = value), do: Time.to_iso8601(value)
  def encode_value(%NaiveDateTime{} = value), do: NaiveDateTime.to_iso8601(value)
  def encode_value(%DateTime{} = value), do: DateTime.to_iso8601(value)
  def encode_value(%_{} = struct), do: struct |> Map.from_struct() |> encode_value()

  def encode_value(values) when is_list(values) do
    if values != [] and Keyword.keyword?(values) do
      Map.new(values, fn {key, value} -> {key_string(key), encode_value(value)} end)
    else
      Enum.map(values, &encode_value/1)
    end
  end

  def encode_value(%{} = map) do
    Map.new(map, fn {key, value} -> {key_string(key), encode_value(value)} end)
  end

  def encode_value(value) when is_tuple(value), do: value |> Tuple.to_list() |> encode_value()
  def encode_value(value), do: encode_scalar(value)

  @doc """
  Drops the `nil`-valued entries of a map. Empty strings, empty lists and `false` are kept.

      iex> Orbital.Artifact.Encoding.compact_map(%{a: 1, b: nil, c: false, d: ""})
      %{a: 1, c: false, d: ""}
  """
  @spec compact_map(map()) :: map()
  def compact_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  @doc """
  Puts `key => value` into a map or keyword list unless `value` is `nil`.

  A list is treated as a keyword list (`Keyword.put/3`), anything else as a map.

      iex> Orbital.Artifact.Encoding.maybe_put(%{a: 1}, :b, nil)
      %{a: 1}
      iex> Orbital.Artifact.Encoding.maybe_put(%{a: 1}, :b, 2)
      %{a: 1, b: 2}
      iex> Orbital.Artifact.Encoding.maybe_put([a: 1], :b, 2)
      [b: 2, a: 1]
  """
  @spec maybe_put(map() | keyword(), term(), term()) :: map() | keyword()
  def maybe_put(container, _key, nil), do: container

  def maybe_put(container, key, value) when is_list(container),
    do: Keyword.put(container, key, value)

  def maybe_put(container, key, value), do: Map.put(container, key, value)

  @doc """
  Like `maybe_put/3` for maps, but also skips the empty string.

      iex> Orbital.Artifact.Encoding.maybe_put_present(%{}, :a, "")
      %{}
      iex> Orbital.Artifact.Encoding.maybe_put_present(%{}, :a, nil)
      %{}
      iex> Orbital.Artifact.Encoding.maybe_put_present(%{}, :a, 0)
      %{a: 0}
  """
  @spec maybe_put_present(map(), term(), term()) :: map()
  def maybe_put_present(map, _key, nil), do: map
  def maybe_put_present(map, _key, ""), do: map
  def maybe_put_present(map, key, value), do: Map.put(map, key, value)

  # ---------------------------------------------------------------------------
  # Numbers
  # ---------------------------------------------------------------------------

  @doc """
  Coerces a number or numeric string to a float, or returns `nil`.

  Integers become floats, binaries are trimmed and must parse completely
  (`"1.5"` and `" 2 "` parse; `"1.5x"` and `""` do not). Everything else is `nil`.

      iex> Orbital.Artifact.Encoding.numeric_or_nil(2)
      2.0
      iex> Orbital.Artifact.Encoding.numeric_or_nil(" 1.5 ")
      1.5
      iex> Orbital.Artifact.Encoding.numeric_or_nil("1.5x")
      nil
      iex> Orbital.Artifact.Encoding.numeric_or_nil(:two)
      nil
  """
  @spec numeric_or_nil(term()) :: float() | nil
  def numeric_or_nil(value) when is_integer(value) or is_float(value), do: value * 1.0
  def numeric_or_nil(value) when is_binary(value), do: parse_float(value)
  def numeric_or_nil(_value), do: nil

  @doc """
  Like `numeric_or_nil/1`, but numbers keep their type: integers stay integers.

      iex> Orbital.Artifact.Encoding.numeric_value(2)
      2
      iex> Orbital.Artifact.Encoding.numeric_value("2")
      2.0
      iex> Orbital.Artifact.Encoding.numeric_value(nil)
      nil
  """
  @spec numeric_value(term()) :: number() | nil
  def numeric_value(value) when is_number(value), do: value
  def numeric_value(value) when is_binary(value), do: parse_float(value)
  def numeric_value(_value), do: nil

  @doc """
  Returns the first element of `values` that `numeric_or_nil/1` accepts, as a float.

      iex> Orbital.Artifact.Encoding.first_number([nil, "x", "3", 4])
      3.0
      iex> Orbital.Artifact.Encoding.first_number([])
      nil
  """
  @spec first_number([term()]) :: float() | nil
  def first_number(values), do: Enum.find_value(values, &numeric_or_nil/1)

  @doc """
  Looks up each of `keys` in `map` in order and returns the first numeric value as a float.

      iex> Orbital.Artifact.Encoding.first_number_in(%{"b" => "2"}, ["a", "b"])
      2.0
      iex> Orbital.Artifact.Encoding.first_number_in(%{}, ["a"])
      nil
  """
  @spec first_number_in(map(), [term()]) :: float() | nil
  def first_number_in(map, keys) do
    Enum.find_value(keys, fn key -> numeric_or_nil(Map.get(map, key)) end)
  end

  defp parse_float(value) do
    case Float.parse(String.trim(value)) do
      {number, ""} -> number
      _other -> nil
    end
  end

  # ---------------------------------------------------------------------------
  # Stable identifiers
  # ---------------------------------------------------------------------------

  @doc """
  Whether `value` is a stable identifier.

  A stable identifier is a string matching `#{inspect(Orbital.Artifact.StableIdValidation.pattern())}`. Atoms
  (other than `nil`) and integers are checked by their string form; the string `"nil"` and
  every other term are rejected.

      iex> Orbital.Artifact.Encoding.stable_id?("sat-1")
      true
      iex> Orbital.Artifact.Encoding.stable_id?(:sat_1)
      true
      iex> Orbital.Artifact.Encoding.stable_id?(12)
      true
      iex> Orbital.Artifact.Encoding.stable_id?("nil")
      false
      iex> Orbital.Artifact.Encoding.stable_id?("has space")
      false
  """
  @spec stable_id?(term()) :: boolean()
  def stable_id?(value) when is_atom(value) and not is_nil(value) do
    value |> Atom.to_string() |> stable_id?()
  end

  def stable_id?(value) when is_integer(value), do: value |> Integer.to_string() |> stable_id?()
  def stable_id?(value) when is_binary(value), do: stable_id_string?(value)
  def stable_id?(_value), do: false

  @doc """
  Strict form of `stable_id?/1` that accepts only binaries (never atoms or integers).

      iex> Orbital.Artifact.Encoding.stable_id_string?("sat-1")
      true
      iex> Orbital.Artifact.Encoding.stable_id_string?(:sat_1)
      false
  """
  @spec stable_id_string?(term()) :: boolean()
  def stable_id_string?("nil"), do: false

  def stable_id_string?(value) when is_binary(value),
    do: Orbital.Artifact.StableIdValidation.valid?(value)

  def stable_id_string?(_value), do: false

  @doc """
  Returns the stable identifier as a string, or `nil` when `value` is not one.

  Atoms and integers are converted to strings first (see `stable_id?/1`).

      iex> Orbital.Artifact.Encoding.stable_id_or_nil(:sat_1)
      "sat_1"
      iex> Orbital.Artifact.Encoding.stable_id_or_nil(5)
      "5"
      iex> Orbital.Artifact.Encoding.stable_id_or_nil("bad id")
      nil
      iex> Orbital.Artifact.Encoding.stable_id_or_nil(nil)
      nil
  """
  @spec stable_id_or_nil(term()) :: String.t() | nil
  def stable_id_or_nil(value) when is_binary(value) do
    if stable_id_string?(value), do: value
  end

  def stable_id_or_nil(value) when is_atom(value) and not is_nil(value) do
    value |> Atom.to_string() |> stable_id_or_nil()
  end

  def stable_id_or_nil(value) when is_integer(value) do
    value |> Integer.to_string() |> stable_id_or_nil()
  end

  def stable_id_or_nil(_value), do: nil

  # ---------------------------------------------------------------------------
  # Canonical JSON and digests
  # ---------------------------------------------------------------------------

  @doc """
  Encodes a term as canonical JSON iodata: maps are emitted with keys sorted bytewise, so
  equal data always encodes to the same bytes.

  Keys are UTF-8 binaries, atom names or decimal integers. Duplicate keys after
  conversion and unsupported keys raise with their path. Values `nil` and `:null`
  encode as JSON null, booleans as booleans and other atoms as artifact names.

      iex> %{b: 1, a: [true, nil, :x]}
      ...> |> Orbital.Artifact.Encoding.canonical_json()
      ...> |> IO.iodata_to_binary()
      ~s({"a":[true,null,"x"],"b":1})
  """
  @spec canonical_json(term()) :: iodata()
  def canonical_json(value) do
    json(value, &json/2)
  catch
    {:json_key_error, reason, map, key} ->
      path = locate_map(value, map, [])
      raise ArgumentError, "#{reason} JSON key at #{inspect(Enum.reverse([key | path]))}"
  end

  defp json(%type{} = value, _) when type in [Date, Time, NaiveDateTime, DateTime],
    do: :json.encode(stringify_keys(value))

  defp json(%_{} = struct, encode), do: json(Map.from_struct(struct), encode)

  defp json(%{} = map, encode) do
    pairs = :maps.to_list(map)

    sorted =
      if Enum.all?(pairs, fn {key, _} -> is_binary(key) end) do
        :lists.keysort(1, pairs)
      else
        pairs
        |> Enum.map(fn {key, v} -> {json_key(key, map), v} end)
        |> then(&:lists.keysort(1, &1))
        |> unique_keys!(map)
      end

    :json.encode_key_value_list(sorted, encode)
  end

  defp json(nil, _), do: "null"
  defp json(:null, _), do: "null"
  defp json(value, _) when is_boolean(value), do: :json.encode(value)

  defp json(value, _) when is_atom(value),
    do: :json.encode(Orbital.Artifact.Identifier.name(value))

  defp json(value, encode), do: :json.encode_value(value, encode)

  defp json_key(key, _) when is_binary(key), do: key
  defp json_key(key, _) when is_atom(key), do: Atom.to_string(key)
  defp json_key(key, _) when is_integer(key), do: Integer.to_string(key)
  defp json_key(key, map), do: throw({:json_key_error, "unsupported", map, key})

  defp unique_keys!(pairs, map) do
    Enum.reduce(pairs, nil, fn {key, _}, previous ->
      if key == previous, do: throw({:json_key_error, "duplicate", map, key})
      key
    end)

    pairs
  end

  # Reconstruct a diagnostic path only for rejected inputs.
  defp locate_map(%_{} = struct, target, path),
    do: locate_map(Map.from_struct(struct), target, path)

  defp locate_map(target, target, path), do: path

  defp locate_map(map, target, path) when is_map(map) do
    Enum.find_value(map, fn {key, child} ->
      if is_binary(key) or is_atom(key) or is_integer(key),
        do: locate_map(child, target, [json_key(key, map) | path])
    end)
  end

  defp locate_map(list, target, path) when is_list(list) do
    list
    |> Enum.with_index()
    |> Enum.find_value(fn {child, i} -> locate_map(child, target, [i | path]) end)
  end

  defp locate_map(_, _, _), do: nil

  @doc """
  Lowercase hexadecimal SHA-256 digest of binary or iodata.

      iex> Orbital.Artifact.Encoding.sha256_hex("abc")
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
  """
  @spec sha256_hex(iodata()) :: String.t()
  def sha256_hex(content) do
    :sha256 |> :crypto.hash(content) |> Base.encode16(case: :lower)
  end

  @doc """
  SHA-256 hex digest of a term's `canonical_json/1` encoding.

      iex> a = Orbital.Artifact.Encoding.content_digest(%{a: 1, b: 2})
      iex> a == Orbital.Artifact.Encoding.content_digest(%{"b" => 2, "a" => 1})
      true
  """
  @spec content_digest(term()) :: String.t()
  def content_digest(value), do: value |> canonical_json() |> sha256_hex()
end
