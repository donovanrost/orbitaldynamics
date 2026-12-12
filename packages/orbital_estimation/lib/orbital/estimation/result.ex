defmodule Orbital.Estimation.Result do
  @moduledoc "Epoch Cartesian estimate, physical covariance, observation records and fit history."
  alias Orbital.Estimation.Matrix, as: M

  defstruct [
    :state,
    :parameters,
    :parameter_order,
    :covariance,
    :correlation,
    :mapped_covariances,
    :residuals,
    :statistics,
    :history,
    :evaluations,
    :updates,
    :termination
  ]

  @doc "Maps joint covariance with six rows of [Φ | S], followed by constant parameter dynamics."
  def map_covariance(p, rows) do
    n = length(p)

    transition =
      Enum.map(rows, &(&1 ++ List.duplicate(0.0, n - length(&1)))) ++ Enum.drop(M.identity(n), 6)

    M.sandwich(transition, p)
  end

  def statistics(records) do
    records
    |> Enum.filter(&(&1.status == :accepted))
    |> Enum.group_by(&{&1.type, &1.frame, &1.units})
    |> Map.new(fn {key, records} ->
      raw = Enum.map(records, & &1.raw) |> M.transpose()
      white = Enum.map(records, & &1.whitened) |> M.transpose()
      n = length(records)

      {key,
       Enum.zip_with(raw, white, fn x, w ->
         %{
           count: n,
           mean: Enum.sum(x) / n,
           rms: :math.sqrt(M.dot(x, x) / n),
           whitened_rms: :math.sqrt(M.dot(w, w) / n)
         }
       end)}
    end)
  end
end
