defmodule Orbital.Astro.Scenario do
  @moduledoc """
  A deterministic mission analysis case.

  `duration_s` and `output_step_s` are seconds. The same scenario input should
  always produce the same trajectory for a given propagator and options.
  """

  alias Orbital.Foundation.{CentralBody, Frame, Spacecraft, StateVector}

  alias Orbital.Foundation.Maneuver.{FiniteBurn, ImpulsiveBurn}

  @propagation_scales [:tdb, :tai, :utc]
  def supported_time_scales, do: @propagation_scales

  @enforce_keys [:id, :spacecraft, :initial_state, :duration_s, :output_step_s, :central_body]
  defstruct [
    :id,
    :spacecraft,
    :initial_state,
    :duration_s,
    :output_step_s,
    :central_body,
    :mean_elements,
    metadata: %{},
    maneuvers: []
  ]

  @type t :: %__MODULE__{
          id: atom() | String.t(),
          spacecraft: Spacecraft.t(),
          initial_state: StateVector.t(),
          duration_s: number(),
          output_step_s: pos_integer() | float(),
          central_body: CentralBody.t(),
          mean_elements: struct() | nil,
          metadata: map(),
          maneuvers: [ImpulsiveBurn.t() | FiniteBurn.t()]
        }

  @doc """
  Creates a mission scenario.
  """
  def new!(id, %Spacecraft{} = spacecraft, %StateVector{} = initial_state, opts \\ []) do
    duration_s = Keyword.fetch!(opts, :duration_s)
    output_step_s = Keyword.get(opts, :output_step_s, duration_s)
    central_body = Keyword.get(opts, :central_body, CentralBody.earth())
    metadata = Keyword.get(opts, :metadata, %{})
    maneuvers = Keyword.get(opts, :maneuvers, [])

    cond do
      id in [nil, ""] ->
        raise ArgumentError, "scenario id is required"

      not non_negative_number?(duration_s) ->
        raise ArgumentError, "duration_s must be non-negative seconds"

      not positive_number?(output_step_s) ->
        raise ArgumentError, "output_step_s must be positive seconds"

      not match?(%CentralBody{}, central_body) ->
        raise ArgumentError, "central_body must be an Orbital.Foundation.CentralBody"

      not Frame.compatible_with_central_body?(initial_state.frame, central_body) ->
        raise ArgumentError, "initial_state frame center must match central_body"

      initial_state.epoch.scale not in @propagation_scales ->
        raise ArgumentError, "unsupported scenario time scale"

      not is_map(metadata) ->
        raise ArgumentError, "metadata must be a map"

      not valid_maneuvers?(maneuvers) ->
        raise ArgumentError,
              "maneuvers must be a list of impulsive or finite burn structs"

      true ->
        %__MODULE__{
          id: id,
          spacecraft: spacecraft,
          initial_state: initial_state,
          duration_s: duration_s,
          output_step_s: output_step_s,
          central_body: central_body,
          mean_elements: Keyword.get(opts, :mean_elements),
          metadata: metadata,
          maneuvers: maneuvers
        }
    end
  end

  @doc "Trajectory output offsets, including the exact duration once even at a fractional step."
  def sample_times(duration_s, output_step_s, format \\ :list) do
    last = last_sample_index(duration_s, output_step_s)
    offset = &sample_offset(&1, last, duration_s, output_step_s)
    if format == :list, do: Enum.map(0..last, offset), else: Stream.map(0..last, offset)
  end

  @doc false
  def last_sample_index(duration_s, output_step_s) do
    full_steps = floor(duration_s / output_step_s)

    if abs(full_steps * output_step_s - duration_s) <= 1.0e-12,
      do: full_steps,
      else: full_steps + 1
  end

  @doc false
  def sample_offset(last, last, duration_s, _step), do: duration_s * 1.0
  def sample_offset(index, _last, _duration_s, step), do: index * step

  defp valid_maneuvers?(maneuvers) when is_list(maneuvers),
    do: Enum.all?(maneuvers, &(is_struct(&1, ImpulsiveBurn) or is_struct(&1, FiniteBurn)))

  defp valid_maneuvers?(_maneuvers), do: false

  defp positive_number?(value), do: (is_integer(value) or is_float(value)) and value > 0
  defp non_negative_number?(value), do: (is_integer(value) or is_float(value)) and value >= 0
end
