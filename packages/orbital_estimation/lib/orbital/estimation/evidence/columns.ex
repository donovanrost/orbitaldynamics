defmodule Orbital.Estimation.Evidence.Columns do
  @moduledoc false
  alias Orbital.Artifact.Encoding

  @labels ~w(id type frame units station_id track_id status reason epoch_scale)a
  @common [:raw, :whitened]
  def residuals(records, initial, method, encoding) do
    {dicts, codes} =
      Enum.reduce(@labels, {%{}, %{}}, fn key, {dicts, codes} ->
        {rev, {_, dict}} =
          Enum.map_reduce(records, {0, %{}}, fn r, {next, dict} ->
            value =
              case key do
                :epoch_scale -> r.epoch.scale
                _ -> Map.fetch!(r, key)
              end

            case Map.fetch(dict, value) do
              {:ok, code} -> {code, {next, dict}}
              :error -> {next, {next + 1, Map.put(dict, value, next)}}
            end
          end)

        values =
          dict
          |> Enum.sort_by(&elem(&1, 1))
          |> Enum.map(fn {v, _} -> Encoding.encode_value(v) end)

        {Map.put(dicts, to_string(key), values), Map.put(codes, to_string(key), rev)}
      end)

    dims = Enum.map(records, &length(&1.units))

    columns =
      Map.merge(codes, %{
        "index" => Enum.map(records, & &1.index),
        "dimension" => dims,
        "component_offsets" => offsets(dims),
        "epoch_seconds" => integers(Enum.map(records, & &1.epoch.seconds), encoding),
        "epoch_femtoseconds" => integers(Enum.map(records, & &1.epoch.femtoseconds), encoding)
      })

    vectors =
      Map.new(
        @common ++
          if(method == "batch",
            do: [:initial],
            else: [:postfit, :smoothed, :innovation_covariance]
          ),
        fn key ->
          rows =
            case key do
              :initial ->
                initial

              :innovation_covariance ->
                Enum.map(records, fn r ->
                  if r.innovation_covariance,
                    do: List.flatten(Orbital.Foundation.Matrix.pack(r.innovation_covariance))
                end)

              _ ->
                Enum.map(records, &Map.fetch!(&1, key))
            end

          {to_string(key),
           %{
             "offsets" => offsets(Enum.map(rows, &length(&1 || []))),
             "values" => numbers(Enum.flat_map(rows, &(&1 || [])), encoding)
           }}
        end
      )

    %{
      "schema_contract" => "od_residuals.v1",
      "method" => method,
      "count" => length(records),
      "columns" => columns,
      "vectors" => vectors,
      "dictionaries" => dicts
    }
  end

  def history(nodes, encoding) do
    first = hd(nodes)

    base = %{
      "schema_contract" => "od_filter_history.v1",
      "count" => length(nodes),
      "axes" => length(first.filtered),
      "epoch_scale" => to_string(first.epoch.scale),
      "epoch_seconds" => integers(Enum.map(nodes, & &1.epoch.seconds), encoding),
      "epoch_femtoseconds" => integers(Enum.map(nodes, & &1.epoch.femtoseconds), encoding),
      "kinds" => Enum.map(nodes, &to_string(&1.kind))
    }

    Enum.reduce(
      [
        filtered: :filtered,
        factor: :covariance_factor,
        smoothed: :smoothed,
        smoothed_factor: :smoothed_factor
      ],
      base,
      fn {name, key}, acc ->
        values = Enum.flat_map(nodes, fn n -> List.flatten(Map.get(n, key, [])) end)
        Map.put(acc, to_string(name), numbers(values, encoding))
      end
    )
  end

  defp offsets(widths), do: [0 | Enum.scan(widths, 0, &+/2)]

  def numbers(values, :json),
    do: %{"dtype" => "float64", "length" => length(values), "values" => values}

  def numbers(values, :base64) do
    bytes = for x <- values, into: <<>>, do: <<x::float-little-64>>

    %{
      "dtype" => "float64",
      "byte_order" => "little",
      "length" => div(byte_size(bytes), 8),
      "data" => Base.encode64(bytes)
    }
  end

  defp integers(values, encoding) do
    unless Enum.all?(values, &(&1 in -9_223_372_036_854_775_808..9_223_372_036_854_775_807)),
      do: raise(ArgumentError, "epoch column exceeds the signed 64-bit range")

    integer_column(values, encoding)
  end

  defp integer_column(values, :json),
    do: %{"dtype" => "int64", "length" => length(values), "values" => values}

  defp integer_column(values, :base64) do
    bytes = for x <- values, into: <<>>, do: <<x::signed-little-64>>

    %{
      "dtype" => "int64",
      "length" => length(values),
      "byte_order" => "little",
      "data" => Base.encode64(bytes)
    }
  end

  def unpack(%{"dtype" => "int64", "length" => n, "values" => values}) when is_list(values) do
    if length(values) == n and
         Enum.all?(values, &(&1 in -9_223_372_036_854_775_808..9_223_372_036_854_775_807)),
       do: {:ok, values},
       else: {:error, :column_length}
  end

  def unpack(%{"dtype" => "int64", "length" => n, "byte_order" => "little", "data" => data})
      when is_binary(data) and is_integer(n) and n >= 0 do
    with {:ok, bytes} <- Base.decode64(data), true <- byte_size(bytes) == n * 8 do
      {:ok, for(<<x::signed-little-64 <- bytes>>, do: x)}
    else
      _ -> {:error, :column_bytes}
    end
  end

  def unpack(%{"dtype" => "float64", "length" => n, "byte_order" => "little", "data" => data})
      when is_binary(data) and is_integer(n) and n >= 0 do
    with {:ok, bytes} <- Base.decode64(data), true <- byte_size(bytes) == n * 8 do
      values = for <<x::little-float-64 <- bytes>>, do: x
      if length(values) == n, do: {:ok, values}, else: {:error, :nonfinite_column}
    else
      _ -> {:error, :column_bytes}
    end
  end

  def unpack(%{"dtype" => "float64", "length" => n, "values" => values}) when is_list(values) do
    if length(values) == n and Enum.all?(values, &is_number/1),
      do: {:ok, values},
      else: {:error, :column_length}
  end

  def unpack(_), do: {:error, :column_format}

  def validate(%{"schema_contract" => "od_residuals.v1"} = t) do
    %{"count" => n, "columns" => c, "dictionaries" => d, "vectors" => vs} = t
    dims = c["dimension"]

    with true <-
           is_list(dims) and length(dims) == n and Enum.all?(dims, &(is_integer(&1) and &1 > 0)),
         true <- c["component_offsets"] == offsets(dims),
         true <- is_list(c["index"]) and Enum.sort(c["index"]) == Enum.to_list(0..(n - 1)//1),
         true <- valid_epochs?(c, n),
         :ok <- validate_codes(c, d, n) do
      keys =
        if t["method"] == "batch",
          do: ~w(raw whitened initial),
          else: ~w(raw whitened postfit smoothed innovation_covariance)

      Enum.reduce_while(keys, :ok, fn k, _ ->
        result = validate_vector(vs[k], dims, k)
        if result == :ok, do: {:cont, :ok}, else: {:halt, result}
      end)
    else
      false -> {:error, :column_shape}
      error -> error
    end
  end

  def validate(%{"schema_contract" => "od_filter_history.v1"} = t) do
    n = t["count"]
    a = t["axes"]
    k = div(a * (a + 1), 2)

    with true <-
           a >= 6 and n > 0 and valid_epochs?(t, n) and length(t["kinds"]) == n and
             Enum.all?(t["kinds"], &(&1 in ~w(output measurement))),
         {:ok, s} <- unpack(t["smoothed"]),
         true <- length(s) in [0, n * a] do
      sizes = [
        {"filtered", n * a},
        {"factor", n * k},
        {"smoothed_factor", if(s == [], do: 0, else: n * k)}
      ]

      Enum.reduce_while(sizes, :ok, fn {key, size}, _ ->
        case unpack(t[key]) do
          {:ok, xs} when length(xs) == size -> {:cont, :ok}
          _ -> {:halt, {:error, :column_length}}
        end
      end)
    else
      _ -> {:error, :column_shape}
    end
  end

  defp valid_epochs?(columns, n) do
    with {:ok, seconds} <- unpack(columns["epoch_seconds"]),
         {:ok, fractions} <- unpack(columns["epoch_femtoseconds"]) do
      length(seconds) == n and length(fractions) == n and Enum.all?(seconds, &is_integer/1) and
        Enum.all?(fractions, &(&1 in 0..999_999_999_999_999))
    else
      _ -> false
    end
  end

  defp validate_codes(c, d, n) do
    if Enum.all?(@labels, fn label ->
         key = to_string(label)
         codes = c[key]
         dict = d[key]

         is_list(dict) and is_list(codes) and length(codes) == n and
           (
             size = length(dict)
             Enum.all?(codes, &(is_integer(&1) and &1 >= 0 and &1 < size))
           )
       end), do: :ok, else: {:error, :dictionary_index}
  end

  defp validate_vector(%{"values" => v, "offsets" => [0 | rest] = offsets}, dims, key)
       when is_list(rest) do
    with {:ok, values} <- unpack(v),
         true <- length(rest) == length(dims) and List.last(offsets) == length(values),
         true <-
           Enum.zip([offsets, rest, dims])
           |> Enum.all?(fn {i, j, d} ->
             width = if key == "innovation_covariance", do: div(d * (d + 1), 2), else: d
             is_integer(i) and is_integer(j) and (j - i) in [0, width]
           end) do
      :ok
    else
      false -> {:error, :vector_offsets}
      e -> e
    end
  end

  defp validate_vector(_, _, _), do: {:error, :vector_offsets}
end
