defmodule Orbital.Estimation.FilterReference do
  @moduledoc false
  alias Orbital.Foundation.Matrix, as: M
  def add(a, b), do: Enum.zip_with(a, b, &M.plus/2)
  def sub(a, b), do: Enum.zip_with(a, b, &M.sub/2)

  def symmetric(a),
    do: Enum.zip_with(a, M.transpose(a), fn x, y -> Enum.zip_with(x, y, &((&1 + &2) * 0.5)) end)

  def scale(a, rows, cols),
    do: Enum.zip_with(a, rows, fn row, r -> Enum.zip_with(row, cols, &(&1 * r * &2)) end)

  def reciprocal(x), do: Enum.map(x, &(1.0 / &1))
  # Right solve with a Cholesky factor. Store the upper triangle in reverse order
  # so the backward substitution uses the same packed solve as the forward pass.
  def right_spd(rows, lower) do
    n = length(lower)

    upper =
      lower
      |> Enum.map(fn row -> row ++ List.duplicate(0.0, n - length(row)) end)
      |> M.transpose()
      |> Enum.reverse()
      |> Enum.with_index(fn row, i -> row |> Enum.reverse() |> Enum.take(i + 1) end)

    Enum.map(rows, fn row ->
      y = M.forward(lower, row) |> Enum.reverse()
      M.forward(upper, y) |> Enum.reverse()
    end)
  end

  def covariance_error(candidate, reference) do
    inv = M.diag(reference) |> Enum.map(&:math.sqrt/1) |> reciprocal()
    scale(sub(candidate, reference), inv, inv) |> List.flatten() |> Enum.map(&abs/1) |> Enum.max()
  end
end
