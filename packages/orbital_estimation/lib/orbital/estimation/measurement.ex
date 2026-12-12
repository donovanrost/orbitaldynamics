defmodule Orbital.Estimation.Measurement do
  @moduledoc """
  A measurement model prepares its time tags, covariance and fixed geometry once.
  Evaluation receives a map from declared epochs to Cartesian states, current
  measurement parameter values, and an arc lookup function. Return a prediction,
  epoch-tagged Cartesian partials and named direct parameter partials. Supply a
  residual explicitly for non-Euclidean observables. Dynamic invalidity excludes
  the measurement only from this linearization.
  """
  @enforce_keys [:epochs, :observed, :covariance, :epoch, :frame, :units, :type]
  defstruct @enforce_keys ++
              [
                parameters: %{},
                data: nil,
                raw_transform: nil,
                raw_lower: nil,
                enabled: true,
                id: nil
              ]

  @type t :: %__MODULE__{}
  @callback prepare(term(), map()) :: {:ok, t()} | {:error, term()}
  @callback evaluate(t(), map(), map(), function()) ::
              {:ok, map()} | {:invalid, term()} | {:error, term()}
end
