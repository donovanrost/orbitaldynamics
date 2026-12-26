defmodule Orbital.Events.WindowMargins.Projection do
  @moduledoc false
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Astro.Propagators.Numerical.DenseEphemeris
  alias Orbital.Foundation.{Epoch, Matrix}

  # Keep epochs exact. Different constraints can share a state and STM,
  # but even neighbouring contacts must retain their own gradients.
  def batch(arc, epochs) do
    seed = Matrix.transpose(arc.seed.factor)

    epochs
    |> Enum.uniq()
    |> Enum.sort()
    |> Map.new(fn t ->
      {t, sample(arc, t, seed)}
    end)
  end

  defp sample(arc, t, seed) do
    e = arc.trajectory.assumptions[:dense_ephemeris]

    with true <- not is_nil(e),
         {:ok, {state, flat} = sample} <- DenseEphemeris.state_and_stm_at(e, t) do
      if arc.noise do
        with {:ok, cov} <- Numerical.covariance_at(arc, Epoch.diff(state.epoch, arc.seed.epoch)),
             do: {:ok, sample, Enum.take(cov.factor, 3), nil, cov.factor}
      else
        n = length(seed)
        rows = Enum.take(flat, 3 * n) |> Enum.chunk_every(n)
        {:ok, sample, rows, seed, nil}
      end
    else
      false -> {:error, :dense_ephemeris_unavailable}
      error -> error
    end
  end

  # Without noise, project the three STM rows before multiplying by the
  # seed factor. For anchored process noise the local factor is already final.
  def project({:ok, {state, _} = sample, rows, seed, factor}, gradient) do
    with {:ok, center, {x, y, z}} <- gradient.(state) do
      row = Enum.zip_with(rows, fn [a, b, c] -> x * a + y * b + z * c end)
      weights = if seed, do: Matrix.mv(seed, row), else: row
      sigma = :math.sqrt(Matrix.dot(weights, weights))
      {:ok, %{center: center, sigma: sigma, weights: weights, factor: factor, sample: sample}}
    end
  end

  def project(error, _), do: error
end
