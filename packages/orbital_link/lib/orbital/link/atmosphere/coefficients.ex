defmodule Orbital.Link.Atmosphere.Coefficients do
  @moduledoc "Offline reader for the two integral coefficient files of ITU-R P.676-13 Annex 2."
  alias Orbital.Artifact.Dataset
  defstruct [:oxygen, :vapour, :dataset]
  @regular Enum.map(2..700, &(&1 / 2))
  @oxygen_grid Enum.sort([118.75 | @regular])

  def parse(part1, part2, source)
      when is_binary(part1) and is_binary(part2) and is_binary(source) do
    with {:ok, oxygen} <- table(part1, @oxygen_grid),
         {:ok, vapour} <- table(part2, @regular) do
      dataset =
        Dataset.collection!(
          %{
            "kind" => "p676.coefficients",
            "source" => source,
            "version" => "P.676-13",
            "provenance" => %{}
          },
          [{"part1", part1}, {"part2", part2}]
        )

      {:ok, %__MODULE__{oxygen: oxygen, vapour: vapour, dataset: dataset}}
    end
  rescue
    ArgumentError -> {:error, :invalid_coefficients}
  end

  def parse(_, _, _), do: {:error, :invalid_coefficients}

  defp table(bytes, grid) do
    rows = String.split(String.trim(bytes), ~r/\r?\n/)

    if length(rows) == length(grid) do
      parsed =
        Enum.zip_with(rows, grid, fn row, expected ->
          case Enum.map(String.split(row), &Float.parse/1) do
            [{f, ""}, {a, ""}, {b, ""}, {c, ""}, {d, ""}] when f == expected -> {a, b, c, d}
            _ -> :invalid
          end
        end)

      if :invalid in parsed,
        do: {:error, :invalid_coefficient_row},
        else: {:ok, Map.new(Enum.zip(grid, parsed))}
    else
      {:error, :invalid_coefficient_grid}
    end
  end

  @doc "Interpolate both coefficient vectors at the carrier frequency in GHz."
  def at(%__MODULE__{} = tables, f) when is_number(f) and f >= 1 and f <= 350 do
    lo = floor(2 * f) / 2
    hi = ceil(2 * f) / 2
    olo = if f >= 118.75 and f < 119, do: 118.75, else: lo
    ohi = if f > 118.5 and f <= 118.75, do: 118.75, else: hi
    {:ok, interpolate(tables.oxygen, olo, ohi, f), interpolate(tables.vapour, lo, hi, f)}
  end

  def at(_, _), do: {:error, :frequency_out_of_range}

  defp interpolate(table, x, x, _), do: Map.fetch!(table, x)

  defp interpolate(table, lo, hi, f) do
    left = Tuple.to_list(Map.fetch!(table, lo))
    right = Tuple.to_list(Map.fetch!(table, hi))
    List.to_tuple(Enum.zip_with(left, right, fn a, b -> a + (b - a) * (f - lo) / (hi - lo) end))
  end
end
