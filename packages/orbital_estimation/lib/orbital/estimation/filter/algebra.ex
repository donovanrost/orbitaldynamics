defmodule Orbital.Estimation.Filter.Algebra do
  @moduledoc false
  alias Orbital.Estimation.Matrix, as: M

  def zeros(n), do: List.duplicate(0.0, n)

  def diagonal(x),
    do: x |> Enum.with_index(fn v, i -> List.replace_at(zeros(length(x)), i, v) end)

  # Solve X A = B with partial pivoting, sharing the elimination across RHSs.
  def right_solve(b, a) do
    rows = Enum.zip_with(M.transpose(a), M.transpose(b), &Kernel.++/2)
    eliminate(rows, [])
  end

  defp eliminate([], upper) do
    solution =
      Enum.reduce(upper, [], fn row, acc ->
        {coeff, rhs} = Enum.split(row, length(acc))
        correction = if acc == [], do: zeros(length(rhs)), else: M.mv(M.transpose(acc), coeff)
        [M.sub(rhs, correction) | acc]
      end)

    {:ok, M.transpose(solution)}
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

  def covariance(factor), do: M.multiply(factor, M.transpose(factor))
  def pack(lower), do: Enum.with_index(lower, fn row, i -> Enum.take(row, i + 1) end)

  def expand(packed),
    do: Enum.map(packed, fn row -> row ++ zeros(length(packed) - length(row)) end)

  def join(a, b), do: Enum.zip_with(a, b, &Kernel.++/2)

  def update(x, factor, h, residual, lower_r, threshold) do
    m = length(residual)
    observed = join(expand(lower_r), M.multiply(h, factor))
    state = Enum.map(factor, &(zeros(m) ++ &1))

    {innovation, conditional} =
      Orbital.Estimation.SquareRoot.lower_factor(observed ++ state) |> Enum.split(m)

    innovation = Enum.map(innovation, &Enum.take(&1, m))
    compact = pack(innovation)
    white = M.forward(compact, residual)
    nis = M.dot(white, white)
    covariance = covariance(innovation)

    if threshold != nil and nis > threshold do
      {:ok, x, factor, :edited, covariance, compact, nis}
    else
      {cross, posterior} = Enum.map(conditional, &Enum.split(&1, m)) |> Enum.unzip()
      {:ok, M.plus(x, M.mv(cross, white)), posterior, :accepted, covariance, compact, nis}
    end
  end
end
