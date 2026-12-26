defmodule Orbital.Link.Atmosphere.Climatology.Reader do
  @moduledoc false
  alias Orbital.Artifact.Encoding

  def parse(bytes, %{name: file, grid: grid, domain: domain, sha: sha}) do
    lines = :binary.split(bytes, "\n", [:global, :trim])
    rows = length(lines)
    if rows != grid.rows, do: throw({min(rows, grid.rows) + 1, 1, :row_count})
    sep = :binary.compile_pattern([" ", "\t", "\r"])

    data =
      lines
      |> Enum.with_index(1)
      |> Enum.map(fn {line, i} ->
        tokens = :binary.split(line, sep, [:global, :trim_all])
        count = length(tokens)
        if count != grid.cols, do: throw({i, min(count, grid.cols) + 1, :column_count})
        encode(tokens, grid.encoding, domain, i, 1, <<>>)
      end)
      |> IO.iodata_to_binary()

    if Encoding.sha256_hex(bytes) == sha,
      do: {:ok, %{grid | data: data}},
      else: {:error, {file, :sha256}}
  catch
    {i, j, reason} -> {:error, {file, i, j, reason}}
  end

  defp encode([], _, _, _, _, acc), do: acc

  defp encode([token | rest], enc, domain, i, j, acc) do
    value = if enc == {16, 1}, do: integer(token, i, j), else: number(token, domain, i, j)

    case enc do
      :float ->
        encode(rest, enc, domain, i, j + 1, <<acc::binary, value::float>>)

      {bits, scale} ->
        limit = Bitwise.bsl(1, bits - 1)
        if abs(value) > limit, do: throw({i, j, :precision})
        n = round(value * scale)
        if n < -limit or n >= limit or n / scale != value, do: throw({i, j, :precision})
        encode(rest, enc, domain, i, j + 1, <<acc::binary, n::signed-size(bits)>>)
    end
  end

  # Missing cells occur in the published vapour and cloud-parameter grids.
  defp number("NaN", :vapour, _, _), do: -1.0
  defp number("NaN", :lognormal, _, _), do: -32.0

  defp number(token, domain, i, j) do
    v =
      try do
        :erlang.binary_to_float(token)
      rescue
        ArgumentError -> integer(token, i, j)
      end

    case domain do
      :lognormal when v == -32 -> throw({i, j, :domain})
      :positive when v <= 0 -> throw({i, j, :domain})
      d when d in [:nonnegative, :vapour] and v < 0 -> throw({i, j, :domain})
      :percent when v < 0 or v > 100 -> throw({i, j, :domain})
      _ -> v
    end
  end

  defp integer(token, i, j) do
    :erlang.binary_to_integer(token) * 1.0
  rescue
    _ -> throw({i, j, :token})
  end
end
