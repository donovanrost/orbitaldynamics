defmodule Orbital.Ccsds.Odm.GpJson do
  @moduledoc false
  alias Orbital.Ccsds.{Header, Omm, ParseError, Segment}
  alias Orbital.Ccsds.Odm.Builder

  @implied %{
    "CENTER_NAME" => "EARTH",
    "REF_FRAME" => "TEME",
    "TIME_SYSTEM" => "UTC",
    "MEAN_ELEMENT_THEORY" => "SGP4"
  }
  @names ~w(OBJECT_NAME OBJECT_ID)
  @mean ~w(EPOCH MEAN_MOTION ECCENTRICITY INCLINATION RA_OF_ASC_NODE ARG_OF_PERICENTER MEAN_ANOMALY)
  @drag ~w(BSTAR MEAN_MOTION_DOT MEAN_MOTION_DDOT)
  @integers ~w(NORAD_CAT_ID EPHEMERIS_TYPE ELEMENT_SET_NO REV_AT_EPOCH)
  @tle @integers ++ @drag ++ ["CLASSIFICATION_TYPE"]
  @required @mean ++ @drag ++ ["NORAD_CAT_ID"]
  @keys Map.new(@names ++ @mean ++ @tle, &{&1, &1})

  def implied, do: @implied

  def decode(bytes, []) do
    with {:ok, rows} <- reduce(bytes, [], fn row, acc -> [row | acc] end),
         do: {:ok, Enum.reverse(rows)}
  end

  def decode(_, _), do: {:error, %ParseError{reason: :invalid_option, keyword: "options"}}

  def reduce(bytes, acc, fun) do
    # Decode each flat object as it closes. Keep arrays distinct from objects,
    # including empty ones, and detect duplicates before map insertion.
    callbacks = %{
      object_start: fn _ -> %{} end,
      object_push: &push/3,
      object_finish: &finish/2,
      array_start: fn
        nil -> {:rows, 0, acc}
        _ -> :nested
      end,
      array_push: fn
        _, :nested -> :nested
        {:record, result}, {:rows, n, rows} -> {:rows, n + 1, emit(fun, result, rows)}
        _, _ -> throw(:invalid_array)
      end,
      array_finish: fn rows, outer -> {rows, outer} end
    }

    case :json.decode(bytes, nil, callbacks) do
      {{:rows, n, results}, nil, ""} when n > 0 -> {:ok, results}
      _ -> invalid()
    end
  rescue
    _ in [ErlangError, ArgumentError, ArithmeticError] -> invalid()
  catch
    :invalid_array -> invalid()
    {:callback, kind, reason, trace} -> :erlang.raise(kind, reason, trace)
  end

  defp emit(fun, result, rows) do
    fun.(result, rows)
  catch
    kind, reason -> throw({:callback, kind, reason, __STACKTRACE__})
  end

  defp invalid, do: {:error, %ParseError{reason: :invalid_json, keyword: "GP_JSON"}}

  defp push(_, _, {:error, _} = error), do: error

  defp push(k, v, map) do
    case @keys do
      %{^k => canonical} -> field(canonical, v, map)
      _ -> error(:unknown_keyword, k)
    end
  end

  defp field(k, _, map) when is_map_key(map, k), do: error(:duplicate_keyword, k)
  defp field(k, :null, map), do: Map.put(map, k, nil)

  defp field(k, v, map) when k in @names or k in ["EPOCH", "CLASSIFICATION_TYPE"] do
    cond do
      not is_binary(v) -> error(:expected_string, k)
      Orbital.Ccsds.Syntax.Whitespace.trim(v) == "" -> error(:empty_value, k)
      true -> Map.put(map, k, :binary.copy(v))
    end
  end

  defp field(k, v, map) when k in @integers do
    cond do
      not is_integer(v) -> error(:expected_integer, k)
      v < 0 or (k == "NORAD_CAT_ID" and v > 999_999_999) -> error(:invalid_value, k)
      true -> Map.put(map, k, v)
    end
  end

  defp field(k, v, map) when is_number(v) do
    Map.put(map, k, v * 1.0)
  rescue
    ArithmeticError -> error(:invalid_number, k)
  end

  defp field(k, _, _), do: error(:expected_number, k)
  defp error(reason, k), do: {:error, %ParseError{reason: reason, keyword: :binary.copy(k)}}

  defp finish({:error, _} = e, {:rows, _, _} = rows), do: {{:record, e}, rows}
  defp finish(fields, {:rows, _, _} = rows), do: {{:record, record(fields)}, rows}
  defp finish(_, outer), do: {:nested, outer}

  defp record(fields) do
    Builder.require_fields(fields, @required, nil)
    Builder.check_epoch(fields["EPOCH"], "UTC", nil, "EPOCH")

    notes =
      for key <- @names,
          is_nil(fields[key]),
          do: %{kind: :blank_mandatory_value, keyword: key, line: nil}

    tle = Map.take(fields, @tle) |> Map.reject(fn {_, v} -> is_nil(v) end)
    meta = Map.merge(@implied, Map.take(fields, @names))
    seg = %Segment{metadata: meta, blocks: %{mean: Map.take(fields, @mean), tle: tle}}

    {:ok,
     %Omm{header: %Header{version: nil}, segments: [seg], deviations: notes, implied: @implied}}
  rescue
    e in ParseError -> {:error, e}
  end
end
