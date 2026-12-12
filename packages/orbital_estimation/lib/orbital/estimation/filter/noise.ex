defmodule Orbital.Estimation.Filter.Noise do
  @moduledoc false
  alias Orbital.Estimation.Filter.Algebra, as: A
  alias Orbital.Estimation.Matrix, as: M
  alias Orbital.Foundation.Vector3

  def build(nil, walk, ids), do: build({:snc, [frame: :inertial, psd: {0, 0, 0}]}, walk, ids)

  def build({:snc, opts}, walk, ids) when is_list(opts) and is_map(walk) do
    with true <- Keyword.keyword?(opts) and Keyword.keys(opts) -- [:frame, :psd] == [],
         frame when frame in [:inertial, :ric] <- opts[:frame],
         {a, b, c} <- opts[:psd],
         true <- Enum.all?([a, b, c], &positive_or_zero?/1),
         true <-
           Enum.all?(walk, fn {key, v} -> key in ids and (v == :constant or valid_walk?(v)) end) do
      rates =
        Enum.map(ids, fn key ->
          case walk[key] do
            {:random_walk, q} -> q
            _ -> 0
          end
        end)

      if Enum.all?([a, b, c | rates], &(&1 == 0)),
        do: {:ok, nil},
        else: {:ok, {frame, [a, b, c], rates}}
    else
      _ -> {:error, :invalid_process_noise}
    end
  end

  def build(_, _, _), do: {:error, :invalid_process_noise}
  defp positive_or_zero?(q), do: Orbital.Foundation.Arguments.finite_number?(q) and q >= 0
  defp valid_walk?({:random_walk, q}), do: positive_or_zero?(q)
  defp valid_walk?(_), do: false

  def factor({frame, psd, rates}, dt, mid, transition) do
    with {:ok, axes} <- axes(frame, mid) do
      # Columns of the integrated white-acceleration square root. Each
      # active axis has one shared position/velocity kick and one velocity kick.
      columns =
        for {q, axis} <- Enum.zip(psd, axes),
            q > 0,
            {r, v} <- [
              {:math.sqrt(q * dt * dt * dt / 3), :math.sqrt(3 * q * dt) / 2},
              {0, :math.sqrt(q * dt) / 2}
            ] do
          Enum.map(axis, &(&1 * r)) ++ Enum.map(axis, &(&1 * v)) ++ A.zeros(length(rates))
        end

      walk =
        for {q, column, e} <-
              Enum.zip([
                rates,
                Enum.drop(M.transpose(transition), 6),
                Enum.drop(M.identity(length(transition)), 6)
              ]),
            q > 0,
            {v, scale} <- [
              {M.plus(column, e), :math.sqrt(q * dt) / 2},
              {M.sub(column, e), :math.sqrt(q * dt / 12)}
            ] do
          Enum.map(v, &(&1 * scale))
        end

      {:ok, M.transpose(columns ++ walk)}
    end
  end

  defp axes(:inertial, _), do: {:ok, M.identity(3)}

  defp axes(:ric, {r, v}) do
    normal = Vector3.cross(r, v)

    if Vector3.norm(r) > 0 and Vector3.norm(normal) > 0 do
      radial = Vector3.scale(r, 1 / Vector3.norm(r))
      cross = Vector3.scale(normal, 1 / Vector3.norm(normal))
      {:ok, Enum.map([radial, Vector3.cross(cross, radial), cross], &Tuple.to_list/1)}
    else
      {:error, :undefined_ric_frame}
    end
  end
end
