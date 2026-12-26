defmodule Orbital.Astro.StationMotion.BLQ do
  @moduledoc """
  Parses station blocks with eleven amplitudes in metres and phase lags
  in degrees, in up, west, south order. CMC is retained as supplied.
  """
  @enforce_keys [:name, :cmc, :rows]
  defstruct @enforce_keys

  def parse(text) when is_binary(text) do
    lines = text |> String.split("\n") |> Enum.with_index(1)
    read(lines, :unknown, %{}, nil, [], 1)
  end

  defp read([], _, sites, nil, _, _) when map_size(sites) > 0, do: {:ok, sites}
  defp read([], _, _, _, _, line), do: error(line, 1, :truncated_block)

  defp read([{raw, i} | rest], cmc, sites, name, rows, _) do
    line = String.trim(raw)

    cond do
      Regex.match?(~r/^\$\$\s*CMC\s*:/i, line) ->
        case Regex.run(~r/^\$\$\s*CMC\s*:\s*(YES|NO)(?:\s|$)/i, line) do
          [_, flag] ->
            read(
              rest,
              if(String.upcase(flag) == "YES", do: :yes, else: :no),
              sites,
              name,
              rows,
              i + 1
            )

          _ ->
            error(i, 1, :invalid_cmc)
        end

      line == "" or String.starts_with?(line, "$$") ->
        read(rest, cmc, sites, name, rows, i + 1)

      is_nil(name) ->
        key = String.upcase(line)

        cond do
          Map.has_key?(sites, key) -> error(i, 1, :duplicate_station)
          length(String.split(line)) >= 11 -> error(i, 1, :invalid_station)
          true -> read(rest, cmc, sites, key, [], i + 1)
        end

      true ->
        with {:ok, row} <- row(String.split(line), i, length(rows) < 3) do
          if length(rows) == 5 do
            coeff = %__MODULE__{name: name, cmc: cmc, rows: Enum.reverse([row | rows])}
            read(rest, cmc, Map.put(sites, name, coeff), nil, [], i + 1)
          else
            read(rest, cmc, sites, name, [row | rows], i + 1)
          end
        end
    end
  end

  defp row(tokens, i, _) when length(tokens) != 11,
    do: error(i, min(length(tokens) + 1, 12), :field_count)

  defp row(tokens, i, amp) do
    tokens
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {token, j}, {:ok, acc} ->
      number = Regex.replace(~r/^([+-]?)\./, token, "\\g{1}0.")

      case Float.parse(number) do
        {v, ""} when amp and v < 0 -> {:halt, error(i, j, :negative_amplitude)}
        {v, ""} when not amp and (v < -180 or v > 360) -> {:halt, error(i, j, :phase_range)}
        {v, ""} -> {:cont, {:ok, [v | acc]}}
        _ -> {:halt, error(i, j, :invalid_number)}
      end
    end)
    |> case do
      {:ok, rev} -> {:ok, Enum.reverse(rev)}
      e -> e
    end
  end

  defp error(i, j, r), do: {:error, %{line: i, field: j, reason: r}}
end
