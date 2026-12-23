defmodule Orbital.Conjunction.Covariance do
  @moduledoc false
  alias Orbital.Astro.{EarthOrientation.Matrix, LocalOrbitalFrame}
  alias Orbital.Foundation.Vector3, as: V

  def inertial({axes, rows}, state) when axes in [:inertial, :rtn] do
    with {:ok, m} <- block(rows) do
      if axes == :inertial do
        {:ok, m, not positive?(m)}
      else
        with {:ok, %{matrix: rotation}} <- LocalOrbitalFrame.prepare(state, :rtn, :inertial) do
          {:ok, Matrix.multiply(Matrix.transpose(rotation), Matrix.multiply(m, rotation)),
           not positive?(m)}
        end
      end
    end
  end

  def inertial(nil, _), do: {:error, :missing_covariance}
  def inertial(_, _), do: {:error, :invalid_covariance}

  defp list(x) when is_tuple(x), do: Tuple.to_list(x)
  defp list(x) when is_list(x), do: x
  defp list(_), do: []

  defp block(rows) do
    with [u, v, w | _] <- list(rows),
         [a, b, c | _] <- list(u),
         [d, e, f | _] <- list(v),
         [g, h, i | _] <- list(w),
         true <- Enum.all?([a, b, c, e, f, i], &is_number/1) and b == d and c == g and f == h do
      {:ok, {{a, b, c}, {b, e, f}, {c, f, i}}}
    else
      _ -> {:error, :invalid_position_covariance}
    end
  end

  def add({a, b, c}, {d, e, f}), do: {V.add(a, d), V.add(b, e), V.add(c, f)}

  def positive?({{a, b, c}, {_, d, e}, {_, _, f}}) when a > 0 do
    pivot = d - b * (b / a)
    off = e - c * (b / a)
    pivot > 0 and f - c * (c / a) - off * (off / pivot) > 0
  end

  def positive?(_), do: false

  def full({axes, rows}, state) when axes in [:rtn, :inertial] do
    rows = Enum.map(list(rows), &list/1)

    cond do
      length(rows) == 3 ->
        {:error, :velocity_covariance_required}

      not Orbital.Foundation.Matrix.shape?(rows, 6, 6) or
          rows != Orbital.Foundation.Matrix.transpose(rows) ->
        {:error, :invalid_covariance}

      axes == :inertial ->
        {:ok, rows}

      true ->
        with {:ok, %{matrix: rotation}} <- LocalOrbitalFrame.prepare(state, :rtn, :inertial) do
          q =
            rotation
            |> Tuple.to_list()
            |> Enum.map(&Tuple.to_list/1)
            |> Orbital.Foundation.Matrix.transpose()

          zeros = [0, 0, 0]
          rot = Enum.map(q, &(&1 ++ zeros)) ++ Enum.map(q, &(zeros ++ &1))
          {:ok, Orbital.Foundation.Matrix.sandwich(rot, rows)}
        end
    end
  end

  def full(_, _), do: {:error, :invalid_covariance}
end
