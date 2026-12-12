defmodule Orbital.Estimation.Filter.Sigma do
  @moduledoc false
  alias Orbital.Foundation.{Arguments, Matrix}

  def settings(opts) do
    with true <- Keyword.keyword?(opts),
         {:ok, values} <- Keyword.validate(opts, alpha: 1.0, beta: 2.0, kappa: 0.0),
         %{alpha: a, beta: b, kappa: k} = config <- Map.new(values),
         true <- Enum.all?([a, b, k], &Arguments.finite_number?/1) and a > 0 and b >= 0 and k >= 0 do
      {:ok, config}
    else
      _ -> {:error, :invalid_sigma_points}
    end
  end

  def weights(factor, %{alpha: alpha, beta: beta, kappa: kappa}) do
    n = length(hd(factor))
    c = alpha * :math.sqrt(n + kappa)
    %{spread: c, shift: n / (c * c), curvature: :math.sqrt(beta + alpha * alpha * kappa / n)}
  end

  def points(x, factor, weights) do
    [
      x
      | Enum.flat_map(Matrix.transpose(factor), fn column ->
          offset = scale(column, weights.spread)
          [Matrix.plus(x, offset), Matrix.sub(x, offset)]
        end)
    ]
  end

  # Work in the chart of the central point. Pair midpoints relative to their
  # own average give positive QR columns even for negative central UT weights.
  def moments([center | others], w, difference \\ &Matrix.sub/2) do
    {odd, even} =
      others
      |> Enum.chunk_every(2)
      |> Enum.map(fn [plus, minus] ->
        a = difference.(plus, center)
        b = difference.(minus, center)
        {scale(Matrix.sub(a, b), 0.5 / w.spread), scale(Matrix.plus(a, b), 0.5)}
      end)
      |> Enum.unzip()

    avg = Enum.zip_with(even, &(Enum.sum(&1) / length(even)))
    delta = scale(avg, w.shift)
    curvature = Enum.map(even, &scale(Matrix.sub(&1, avg), 1 / w.spread))

    {Matrix.plus(center, delta), Matrix.transpose(odd),
     Matrix.transpose([scale(delta, w.curvature) | curvature])}
  end

  defp scale(v, k), do: Enum.map(v, &(&1 * k))
end
