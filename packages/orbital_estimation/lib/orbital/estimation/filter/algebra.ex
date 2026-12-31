defmodule Orbital.Estimation.Filter.Algebra do
  @moduledoc false
  alias Orbital.Estimation.Native

  def update(x, factor, h, residual, lower_r, threshold) do
    complete(:design, x, factor, h, residual, lower_r, threshold, nil) |> result()
  end

  def update_projected(x, factor, projected, residual, noise, threshold) do
    complete(:projected, x, factor, projected, residual, noise, threshold, nil) |> result()
  end

  defp result({x, factor, status, nis, {s, packed, _}, nil}),
    do: {:ok, x, factor, status, s, packed, nis}

  def complete(mode, x, factor, columns, residual, noise, threshold, transform) do
    case Native.filter_update({mode, x, factor, columns, residual, noise, threshold, transform}) do
      :arithmetic ->
        raise ArithmeticError

      :dimensions ->
        raise ArgumentError, "invalid filter input"

      {:edited, nis, innovation, raw} ->
        {x, factor, :edited, nis, innovation, raw}

      {{:accepted, mean, root}, nis, innovation, raw} ->
        {mean, root, :accepted, nis, innovation, raw}
    end
  end
end
