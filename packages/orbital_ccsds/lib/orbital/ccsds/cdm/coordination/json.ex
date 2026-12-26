defmodule Orbital.Ccsds.Cdm.Coordination.Json do
  @moduledoc false
  alias Orbital.Ccsds.ParseError
  alias Orbital.Ccsds.Cdm.Coordination.Fields

  # OTP keeps the array accumulator inside its opaque continuation. Use a
  # private, feed-scoped sink so even an unfinished array drains each chunk.
  def new do
    ref = make_ref()

    callbacks = %{
      object_start: fn
        :root -> :first_key
        :rows -> Fields.start_row()
        _ -> :nested
      end,
      object_push: &push/3,
      object_finish: fn
        :first_key, outer -> {{:record, Fields.start_row()}, outer}
        tag, outer when is_atom(tag) -> {tag, outer}
        state, outer -> {{:record, state}, outer}
      end,
      array_start: fn
        :root -> :rows
        :first_key -> :rows
        _ -> :nested
      end,
      array_push: fn
        {:record, state}, :rows -> emit(ref, state)
        _, :nested -> :nested
        _, _ -> invalid(ref)
      end,
      array_finish: fn rows, outer -> {rows, outer} end,
      integer: fn _ -> :number end,
      float: fn _ -> :number end
    }

    {ref, callbacks, :first, nil, 1}
  end

  defp push(_, _, :nested), do: :nested
  defp push("tracssCdms", :rows, :first_key), do: :wrapper
  defp push("tracssCdms", _, _), do: :invalid
  defp push(_, :rows, _), do: :invalid
  defp push(k, v, :first_key), do: push(k, v, Fields.start_row())
  defp push(_, _, :wrapper), do: :invalid
  defp push(_, _, :invalid), do: :invalid
  defp push(_, _, %ParseError{} = e), do: e

  defp push(k, v, state) do
    Fields.push(Fields.column(k, nil), v, state, :json, nil)
  rescue
    e in ParseError -> e
  end

  def feed({ref, callbacks, mode, cont, n}, bytes) do
    Process.put(ref, {n, []})

    try do
      {mode, cont} = read(bytes, mode, cont, callbacks, ref)
      {n, rows} = Process.get(ref)
      {Enum.reverse(rows), {ref, callbacks, mode, cont, n}}
    rescue
      _ in [ErlangError, ArgumentError, ArithmeticError] -> invalid(ref)
    after
      Process.delete(ref)
    end
  end

  defp read(<<c, rest::binary>>, mode, nil, cb, ref) when c in [32, 9, 10, 13],
    do: read(rest, mode, nil, cb, ref)

  defp read("", mode, cont, _, _), do: {mode, cont}
  defp read(:eof, mode, nil, _, _) when mode != :first, do: {mode, nil}
  defp read(:eof, _, _, _, ref), do: invalid(ref)
  defp read(_, :done, _, _, ref), do: invalid(ref)

  defp read(bytes, mode, cont, cb, ref) do
    result =
      if cont, do: :json.decode_continue(bytes, cont), else: :json.decode_start(bytes, :root, cb)

    case result do
      {:continue, next} ->
        {mode, next}

      {value, :root, rest} when value in [:rows, :wrapper] and mode == :first ->
        read(rest, :done, nil, cb, ref)

      {{:record, state}, :root, rest} ->
        emit(ref, state)
        read(rest, :bulk, nil, cb, ref)

      _ ->
        invalid(ref)
    end
  end

  defp emit(ref, state) do
    {n, rows} = Process.get(ref)

    result =
      try do
        case state do
          %ParseError{} = e -> {:error, ParseError.member(e, n)}
          _ -> {:ok, Fields.end_row(state, :json, nil)}
        end
      rescue
        e in ParseError -> {:error, ParseError.member(e, n)}
      end

    Process.put(ref, {n + 1, [result | rows]})
    :rows
  end

  defp invalid(ref) do
    ParseError.fail(:invalid_json, nil, "JSON")
  rescue
    e in ParseError -> raise ParseError.member(e, elem(Process.get(ref), 0))
  end
end
