defmodule Orbital.OrbitData.ElementBatch do
  @moduledoc false
  alias Orbital.OrbitData.EncodeError

  def write(rows, target, policy, encode, identify, {opening, closing} \\ {"", ""}) do
    unless policy in [:halt, :skip], do: raise(ArgumentError, "invalid on_row_error")
    {initial, sink} = Collectable.into(target)

    result =
      Enum.reduce_while(rows, {initial, [], 0, 0, []}, fn item, {acc, buf, i, n, errors} ->
        case encode.(item) do
          {:ok, bytes} ->
            buf = [bytes | if(n == 0, do: [opening], else: buf)]

            if rem(n + 1, 512) == 0 do
              {:cont, {flush(sink, acc, buf), [], i + 1, n + 1, errors}}
            else
              {:cont, {acc, buf, i + 1, n + 1, errors}}
            end

          {:error, error} ->
            id = identify.(item)
            error = %{error | row: i, id: id}

            if policy == :halt do
              {:halt, {:error, acc, error}}
            else
              {:cont, {acc, buf, i + 1, n, [{i, id, error} | errors]}}
            end
        end
      end)

    case result do
      {:error, acc, error} ->
        sink.(acc, :halt)
        {:error, error}

      {acc, _, _, 0, _} when opening != "" ->
        sink.(acc, :halt)
        {:error, %EncodeError{field: :collection, keyword: "ndm", reason: :empty_collection}}

      {acc, buf, _, n, errors} ->
        acc = if closing == "" and buf == [], do: acc, else: flush(sink, acc, [closing | buf])
        output = sink.(acc, :done)
        {:ok, %{rows_written: n, skipped: Enum.reverse(errors), output: output}}
    end
  end

  defp flush(sink, acc, buf), do: sink.(acc, {:cont, IO.iodata_to_binary(Enum.reverse(buf))})
end
