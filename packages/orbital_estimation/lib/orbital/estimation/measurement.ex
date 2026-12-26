defmodule Orbital.Estimation.Measurement do
  @moduledoc """
  A measurement model prepares its time tags, covariance and fixed geometry once.
  Evaluation receives a map from declared epochs to Cartesian states and current
  measurement parameter values. Return a prediction,
  epoch-tagged Cartesian partials and named direct parameter partials. Declare a
  period per component for periodic observables. Dynamic invalidity excludes
  the measurement only from this linearization.
  """
  @enforce_keys [:epochs, :observed, :covariance, :epoch, :frame, :units, :type]
  defstruct @enforce_keys ++
              [
                periods: nil,
                station_id: nil,
                track_id: nil,
                propagation_epoch: nil,
                parameter_units: %{},
                parameters: %{},
                data: nil,
                raw_transform: nil,
                raw_lower: nil,
                enabled: true,
                id: nil
              ]

  def difference(%{periods: nil}, a, b), do: Orbital.Foundation.Matrix.sub(a, b)

  def difference(%{periods: periods}, a, b) do
    Enum.zip_with([a, b, periods], fn [x, y, period] ->
      d = x - y
      if is_number(period) and period > 0, do: d - period * round(d / period), else: d
    end)
  end

  def valid_periods?(nil, _), do: true

  def valid_periods?(periods, n) do
    is_list(periods) and length(periods) == n and
      Enum.all?(
        periods,
        &(is_nil(&1) or (Orbital.Foundation.Arguments.finite_number?(&1) and &1 >= 0))
      )
  end

  @type t :: %__MODULE__{}
  @callback prepare(term(), map()) :: {:ok, t()} | {:error, term()}
  @doc "Prepare inputs together, returning one result per input in the original order."
  @callback prepare_many([term()], map()) :: [{:ok, t()} | {:error, term()}]
  @optional_callbacks prepare_many: 2
  @callback evaluate(t(), map(), map()) ::
              {:ok, map()} | {:invalid, term()} | {:error, term()}
end
