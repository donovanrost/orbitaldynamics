defmodule Orbital.Foundation.BracketedRoot do
  @moduledoc "Chandrupatla root refinement for a scalar function bracketed by opposite signs."
  def solve(f, {x, gx} = a, {y, gy} = b, controls) do
    cond do
      gx == 0 -> {:ok, a, a, x, gx, 0, 0}
      gy == 0 -> {:ok, b, b, y, gy, 0, 0}
      same_sign?(gx, gy) -> {:error, :not_bracketed}
      true -> iterate(f, a, b, 0.5, controls, 0)
    end
  end

  defp iterate(f, {x, gx} = a, {y, _gy} = b, fraction, controls, n) do
    width = abs(y - x)
    midpoint = x + (y - x) / 2

    cond do
      midpoint == x or midpoint == y ->
        {:error, :root_epoch_resolution_insufficient}

      width <= controls.root_tolerance_s ->
        with {:ok, value} <- f.(midpoint) do
          {left, right} = if x < y, do: {a, b}, else: {b, a}
          {:ok, left, right, midpoint, value, n, n + 1}
        end

      n >= controls.root_max_iterations ->
        {:error,
         {:root_refinement_not_converged,
          %{root_iterations: n, remaining_event_time_bracket_s: width}}}

      true ->
        minimum = min(0.5, controls.root_tolerance_s / (2 * width))
        t = x + (y - x) * max(minimum, min(1 - minimum, fraction))
        trial = if t == x or t == y, do: midpoint, else: t

        with {:ok, value} <- f.(trial) do
          if value == 0 do
            point = {trial, value}
            {:ok, point, point, trial, value, n + 1, n + 1}
          else
            {opposite, discarded} = if same_sign?(value, gx), do: {b, a}, else: {a, b}
            next = iqi_fraction({trial, value}, opposite, discarded)
            iterate(f, {trial, value}, opposite, next, controls, n + 1)
          end
        end
    end
  end

  # Chandrupatla's normalized admissibility test selects inverse quadratic
  # interpolation only when its trial lies safely within the new bracket.
  defp iqi_fraction({x, g}, {y, h}, {z, k}) when h != k and g != k do
    xi = (x - y) / (z - y)
    phi = (g - h) / (k - h)

    if xi > 0 and xi < 1 and phi > 1 - :math.sqrt(1 - xi) and phi < :math.sqrt(xi) do
      g / (g - h) * k / (k - h) + (z - x) / (y - x) * g / (g - k) * h / (h - k)
    else
      0.5
    end
  end

  defp iqi_fraction(_, _, _), do: 0.5

  defp same_sign?(left, right) do
    (left < 0.0 and right < 0.0) or (left > 0.0 and right > 0.0)
  end

  @doc "Golden-section search for a negative interior sample, stopping early when one is found."
  @golden 0.6180339887498949
  def interior_minimum(at, a, b, mode \\ :first_negative)
      when mode in [:first_negative, :refine] do
    x = b - @golden * (b - a)
    y = a + @golden * (b - a)
    with {:ok, l} <- at.(x), {:ok, r} <- at.(y), do: minimum(at, a, b, x, y, l, r, 32, mode)
  end

  defp minimum(_, _, _, _, _, l, r, 0, _), do: {:ok, min(l, r)}
  defp minimum(_, _, _, _, _, {g, _} = l, _, _, :first_negative) when g < 0, do: {:ok, l}
  defp minimum(_, _, _, _, _, _, {g, _} = r, _, :first_negative) when g < 0, do: {:ok, r}

  defp minimum(at, a, b, x, y, l, r, n, mode) do
    if elem(l, 0) < elem(r, 0) do
      z = y - @golden * (y - a)
      with {:ok, v} <- at.(z), do: minimum(at, a, y, z, x, v, l, n - 1, mode)
    else
      z = x + @golden * (b - x)
      with {:ok, v} <- at.(z), do: minimum(at, x, b, y, z, r, v, n - 1, mode)
    end
  end
end
