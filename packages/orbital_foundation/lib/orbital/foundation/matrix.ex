defmodule Orbital.Foundation.Matrix do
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

  @doc "A square factor for a symmetric positive semidefinite matrix, including null axes."
  def psd_factor(a, n) do
    with true <- n > 0 and shape?(a, n, n),
         variances = diag(a),
         true <- Enum.all?(variances, &(&1 >= 0)),
         scales = Enum.map(variances, &:math.sqrt/1),
         true <-
           Enum.zip([a, transpose(a), scales])
           |> Enum.all?(fn {r, c, s} ->
             Enum.zip([r, c, scales])
             |> Enum.all?(fn {x, y, t} ->
               abs(x - y) <= 1.0e-13 * s * t and (s * t != 0 or x == 0)
             end)
           end),
         standardized =
           Enum.zip_with(a, scales, fn row, s ->
             Enum.zip_with(row, scales, fn x, t -> if s * t == 0, do: 0.0, else: x / s / t end)
           end),
         {:ok, lower} <- psd_columns(standardized) do
      {:ok, Enum.zip_with(lower, scales, fn row, s -> Enum.map(row, &(&1 * s)) end)}
    else
      _ -> {:error, :invalid_covariance}
    end
  end

  defp psd_columns([]), do: {:ok, []}

  defp psd_columns([[pivot | off] | rest]) do
    cond do
      pivot < -1.0e-13 ->
        {:error, :invalid_covariance}

      pivot <= 0 and Enum.any?(off, &(abs(&1) > 1.0e-13)) ->
        {:error, :invalid_covariance}

      true ->
        root = :math.sqrt(max(0.0, pivot))
        column = Enum.map(off, fn v -> if root == 0, do: 0.0, else: v / root end)

        reduced =
          Enum.zip_with(rest, column, fn [_ | row], x ->
            Enum.zip_with(row, column, &(&1 - x * &2))
          end)

        with {:ok, lower} <- psd_columns(reduced) do
          {:ok, [[root | zeros(length(off))] | Enum.zip_with(column, lower, &[&1 | &2])]}
        end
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

  def zeros(n), do: List.duplicate(0.0, n)

  def diagonal(x),
    do: x |> Enum.with_index(fn v, i -> List.replace_at(zeros(length(x)), i, v) end)

  # Solve X A = B with partial pivoting, sharing the elimination across RHSs.
  def right_solve(b, a) do
    rows = Enum.zip_with(transpose(a), transpose(b), &Kernel.++/2)
    eliminate(rows, [])
  end

  defp eliminate([], upper) do
    solution =
      Enum.reduce(upper, [], fn row, acc ->
        {coeff, rhs} = Enum.split(row, length(acc))
        correction = if acc == [], do: zeros(length(rhs)), else: mv(transpose(acc), coeff)
        [sub(rhs, correction) | acc]
      end)

    {:ok, transpose(solution)}
  end

  defp eliminate(rows, upper) do
    pivot = Enum.max_by(rows, &abs(hd(&1)))

    case pivot do
      [d | _] when d == 0 ->
        {:error, :singular_transition}

      [d | tail] ->
        u = Enum.map(tail, &(&1 / d))

        rest =
          Enum.map(List.delete(rows, pivot), fn [k | r] -> Enum.zip_with(r, u, &(&1 - k * &2)) end)

        eliminate(rest, [u | upper])
    end
  end

  def covariance(factor), do: multiply(factor, transpose(factor))
  def pack(lower), do: Enum.with_index(lower, fn row, i -> Enum.take(row, i + 1) end)

  def expand(packed),
    do: Enum.map(packed, fn row -> row ++ zeros(length(packed) - length(row)) end)

  def join(a, b), do: Enum.zip_with(a, b, &Kernel.++/2)
end
