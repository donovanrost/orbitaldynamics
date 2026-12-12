defmodule Orbital.Estimation.Matrix do
  @moduledoc false
  alias Orbital.Foundation.Arguments

  def identity(n), do: for(i <- 1..n, do: for(j <- 1..n, do: if(i == j, do: 1.0, else: 0.0)))
  def transpose(a), do: Enum.zip_with(a, & &1)
  def dot(x, y), do: dot(x, y, 0.0)
  defp dot([], [], s), do: s
  defp dot([x | xs], [y | ys], s), do: dot(xs, ys, s + x * y)
  def mv(a, x), do: Enum.map(a, &dot(&1, x))
  def multiply(a, b), do: b |> transpose() |> Enum.map(&mv(a, &1)) |> transpose()
  def sandwich(a, p), do: multiply(multiply(a, p), transpose(a))
  def plus(a, b), do: Enum.zip_with(a, b, &Kernel.+/2)
  def sub(a, b), do: Enum.zip_with(a, b, &Kernel.-/2)
  def times(a, b), do: Enum.zip_with(a, b, &Kernel.*/2)
  def diag(a), do: a |> Enum.with_index() |> Enum.map(fn {row, i} -> Enum.at(row, i) end)

  def vector?(x, n),
    do: is_list(x) and length(x) == n and Enum.all?(x, &Arguments.finite_number?/1)

  def shape?(a, m, n), do: is_list(a) and length(a) == m and Enum.all?(a, &vector?(&1, n))

  # Store each lower triangular row only through its diagonal.
  def cholesky(a, n) do
    with true <- n > 0 and shape?(a, n, n),
         variances = diag(a),
         true <- Enum.all?(variances, &(&1 > 0)),
         scales = Enum.map(variances, &:math.sqrt/1),
         true <-
           Enum.zip([a, transpose(a), scales])
           |> Enum.all?(fn {row, column, si} ->
             Enum.zip([row, column, scales])
             |> Enum.all?(fn {x, y, sj} -> abs(x - y) <= 1.0e-13 * si * sj end)
           end) do
      Enum.reduce_while(a, {:ok, []}, fn row, {:ok, lower} ->
        prefix = forward(lower, row)
        pivot = Enum.at(row, length(lower)) - dot(prefix, prefix)

        if pivot > 0,
          do: {:cont, {:ok, lower ++ [prefix ++ [:math.sqrt(pivot)]]}},
          else: {:halt, {:error, :invalid_covariance}}
      end)
    else
      _ -> {:error, :invalid_covariance}
    end
  end

  def forward(rows, b), do: solve(rows, b, [])
  defp solve([], _, xs), do: xs

  defp solve([row | rest], [b | bs], xs) do
    {prefix, [d]} = Enum.split(row, length(xs))
    solve(rest, bs, xs ++ [(b - dot(prefix, xs)) / d])
  end

  def whitening(l) do
    if Enum.all?(l, fn row -> Enum.all?(Enum.drop(row, -1), &(&1 == 0)) end),
      do: {:diagonal, Enum.map(l, &(1.0 / List.last(&1)))},
      else: {:lower, l}
  end

  def whiten_rows({:diagonal, inv}, rows),
    do: Enum.zip_with(rows, inv, fn row, s -> Enum.map(row, &(&1 * s)) end)

  def whiten_rows({:lower, l}, rows), do: whiten(l, rows)

  def whiten(l, rows), do: rows |> transpose() |> Enum.map(&forward(l, &1)) |> transpose()

  def correlation(p) do
    sigmas = Enum.map(diag(p), &:math.sqrt/1)

    Enum.zip_with(p, sigmas, fn row, s ->
      Enum.zip_with(row, sigmas, fn v, t -> v / (s * t) end)
    end)
  end
end
