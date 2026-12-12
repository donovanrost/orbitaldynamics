defmodule Orbital.Estimation.Result do
  @moduledoc "Epoch Cartesian estimate, physical covariance, observation records and fit history."
  alias Orbital.Estimation.Matrix, as: M

  defstruct [
    :configuration,
    :initial_residuals,
    :state,
    :parameters,
    :parameter_order,
    :covariance,
    :correlation,
    :mapped_covariances,
    :reporting_states,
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

  @doc false
  def record(o) do
    m = o.measurement

    %{
      index: o.index,
      id: m.id,
      track_id: m.track_id,
      propagation_epoch: m.propagation_epoch || List.last(m.epochs),
      station_id: m.station_id,
      epoch: m.epoch,
      frame: m.frame,
      units: m.units,
      type: m.type,
      raw: nil,
      whitened: nil,
      mahalanobis_squared: nil,
      reason: nil
    }
  end

  def statistics(records), do: records |> Enum.reduce(%{}, &accumulate/2) |> summarize()

  @doc false
  def accumulate(%{status: :accepted} = rec, groups) do
    key = {rec.type, rec.frame, rec.units}

    entry =
      Map.get_lazy(groups, key, fn -> {0, List.duplicate({0.0, 0.0, 0.0}, length(rec.raw))} end)

    {n, sums} = entry

    values =
      Enum.zip_with([rec.raw, rec.whitened, sums], fn [x, w, {sum, ss, ws}] ->
        {sum + x, ss + x * x, ws + w * w}
      end)

    Map.put(groups, key, {n + 1, values})
  end

  def accumulate(_, groups), do: groups

  @doc false
  def summarize(groups) do
    Map.new(groups, fn {key, {n, values}} ->
      {key,
       Enum.map(values, fn {sum, ss, ws} ->
         %{count: n, mean: sum / n, rms: :math.sqrt(ss / n), whitened_rms: :math.sqrt(ws / n)}
       end)}
    end)
  end
end
