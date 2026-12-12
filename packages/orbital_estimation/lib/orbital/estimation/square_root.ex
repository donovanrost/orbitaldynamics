defmodule Orbital.Estimation.SquareRoot do
  @moduledoc false
  alias Orbital.Estimation.Matrix, as: M

  # Upper trapezoid of [R | z], with leading zeros omitted from each row.
  @block_size 64
  def new(n), do: {for(k <- n..1//-1, do: List.duplicate(0.0, k + 1)), [], 0}

  def add({upper, buffer, count}, row) when count + 1 == @block_size do
    previous = Enum.with_index(upper, fn tail, i -> List.duplicate(0.0, i) ++ tail end)
    columns = M.transpose(previous ++ Enum.reverse([row | buffer]))
    {householder(columns), [], 0}
  end

  def add({upper, buffer, count}, row), do: {upper, [row | buffer], count + 1}

  # Reflect each column onto its leading axis. The sign avoids cancellation.
  defp householder([_rhs]), do: []

  defp householder([[head | tail] = column | rest]) do
    norm = :math.sqrt(M.dot(column, column))
    diagonal = if head >= 0, do: -norm, else: norm

    {top, remaining} =
      if norm == 0 do
        Enum.map(rest, fn [a | xs] -> {a, xs} end) |> Enum.unzip()
      else
        # Normalizing by the leading entry bounds each reflector component by one.
        reflector = [1.0 | Enum.map(tail, &(&1 / (head - diagonal)))]
        beta = 2.0 / M.dot(reflector, reflector)

        Enum.map(rest, fn y ->
          weight = beta * M.dot(reflector, y)
          [a | xs] = Enum.zip_with(y, reflector, fn b, v -> b - weight * v end)
          {a, xs}
        end)
        |> Enum.unzip()
      end

    [[diagonal | top] | householder(remaining)]
  end

  defp givens([], [_]), do: []
  defp givens([row | rest], [x | xs]) when x == 0, do: [row | givens(rest, xs)]

  defp givens([[d | tail] | rest], [x | xs]) do
    scale = max(abs(d), abs(x))
    hyp = scale * :math.sqrt((d / scale) ** 2 + (x / scale) ** 2)
    c = d / hyp
    s = x / hyp
    {top, bottom} = rotate(tail, xs, c, s, [], [])
    [[hyp | top] | givens(rest, bottom)]
  end

  defp rotate([], [], _, _, top, bottom), do: {Enum.reverse(top), Enum.reverse(bottom)}

  defp rotate([a | as], [b | bs], c, s, top, bottom),
    do: rotate(as, bs, c, s, [c * a + s * b | top], [c * b - s * a | bottom])

  def solution({upper, buffer, _count}) do
    rows = Enum.reduce(Enum.reverse(buffer), upper, fn row, r -> givens(r, row) end)
    d = Enum.map(rows, &abs(hd(&1)))

    if Enum.min(d) <= Enum.max(d) * length(rows) * 2.22e-15 do
      {:error, :rank_deficient}
    else
      {z, upper} = Enum.map(rows, &List.pop_at(&1, -1)) |> Enum.unzip()
      {:ok, back(upper, z), :math.sqrt(M.dot(z, z) / length(rows)), upper}
    end
  end

  defp back(u, b),
    do: M.forward(Enum.map(Enum.reverse(u), &Enum.reverse/1), Enum.reverse(b)) |> Enum.reverse()

  def covariance(u, scales) do
    inv = M.identity(length(u)) |> Enum.map(&back(u, &1)) |> M.transpose()
    physical = Enum.zip_with(inv, scales, fn row, s -> Enum.map(row, &(&1 * s)) end)
    M.multiply(physical, M.transpose(physical))
  end
end
