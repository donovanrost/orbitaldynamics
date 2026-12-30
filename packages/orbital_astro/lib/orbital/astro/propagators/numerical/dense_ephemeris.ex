defmodule Orbital.Astro.Propagators.Numerical.DenseEphemeris do
  @moduledoc "Finite, indexed DOP853 step polynomials with one-sided impulse boundary states."
  alias Orbital.Foundation.Epoch
  alias Orbital.Astro.Propagators.Numerical.Native
  @row_bytes 50 * 8

  defstruct [
    :reference_epoch,
    :stepper,
    :segments,
    :jumps,
    :final,
    :origin,
    :duration,
    :final_columns,
    switch_limits: %{}
  ]

  @doc "Number of retained integration steps."
  def step_count(%__MODULE__{segments: rows}) when is_tuple(rows), do: tuple_size(rows)

  def step_count(%__MODULE__{segments: rows})
      when is_binary(rows) and rem(byte_size(rows), @row_bytes) == 0,
      do: div(byte_size(rows), @row_bytes)

  def step_count(%__MODULE__{}), do: 0

  defp segments(rows) when is_binary(rows), do: rows
  defp segments(rows), do: rows |> Enum.reverse() |> List.to_tuple()

  @doc false
  def assumptions(%{retained: _, controller: %{settings: %{retain_steps: limit}}} = c)
      when limit > 0 do
    %{
      dense_ephemeris: %__MODULE__{
        stepper: c.stepper,
        segments: segments(c.retained),
        reference_epoch: c.reference_epoch,
        jumps: Map.new(c.jumps, fn {t, y} -> {t * 1.0, y} end),
        switch_limits: Map.new(Map.get(c, :switch_limits, []), fn {t, y} -> {t * 1.0, y} end),
        final: c.state,
        final_columns: Map.get(c, :columns),
        origin: c.origin,
        duration: c.elapsed_s
      }
    }
  end

  def assumptions(_), do: %{}

  @doc "Samples the state at an absolute epoch. An impulse defaults to its right limit."
  def at(e, t, side \\ :right)

  def at(e, t, side) when side in [:left, :right] do
    with {:ok, elapsed, epoch} <- coordinate(e, t) do
      case sample(e, elapsed, side, :state) do
        :final -> {:ok, e.final}
        {:error, _} = error -> error
        y -> state(e, epoch, y)
      end
    end
  end

  def at(_, _, _), do: {:unknown, :outside_state_source_coverage}

  @doc "Samples the row-major augmented matrix, optionally at the left limit of an impulse."
  def stm_at(e, t, side \\ :right)

  def stm_at(e, t, side) do
    with {:ok, {_, flat}} <- state_and_stm_at(e, t, side), do: {:ok, flat}
  end

  @doc "Samples the state and row-major transition matrix in a single interpolation."
  def state_and_stm_at(e, t, side \\ :right)
  def state_and_stm_at(%{final_columns: nil}, _, _), do: {:error, :stm_unavailable}

  def state_and_stm_at(e, t, side) when side in [:left, :right] do
    with {:ok, elapsed, epoch} <- coordinate(e, t) do
      {st, columns} =
        case sample(e, elapsed, side, :all) do
          :final ->
            {e.final, e.final_columns}

          {[r | rs], [v | vs]} ->
            {:ok, st} = state(e, epoch, {r, v})
            {st, {rs, vs}}
        end

      {:ok, {st, Orbital.Astro.Propagators.Numerical.Variational.matrix(columns)}}
    end
  end

  def state_and_stm_at(_, _, _), do: {:unknown, :outside_state_source_coverage}

  defp coordinate(e, %Epoch{scale: scale} = epoch) when scale == e.reference_epoch.scale do
    if Epoch.compare(epoch, e.reference_epoch) != :lt and
         Epoch.compare(epoch, e.final.epoch) != :gt do
      {:ok, Epoch.diff(epoch, e.reference_epoch), epoch}
    else
      {:unknown, :outside_state_source_coverage}
    end
  end

  defp coordinate(e, t) when is_number(t) and t >= e.origin and t <= e.origin + e.duration do
    elapsed = if t == e.origin + e.duration, do: e.duration, else: t - e.origin
    {:ok, elapsed, Epoch.new!(t, e.final.epoch.scale)}
  end

  defp coordinate(_, _), do: {:unknown, :outside_state_source_coverage}

  defp sample(e, elapsed, side, mode) do
    case Map.get(e.jumps, elapsed * 1.0) || Map.get(e.switch_limits, elapsed * 1.0) do
      {left, _} when side == :left ->
        left

      {_, right} ->
        right

      nil when elapsed == e.duration ->
        :final

      nil when is_binary(e.segments) ->
        case Native.interpolate(e.segments, elapsed) do
          {:ok, y} -> y
          error -> error
        end

      nil ->
        segment = lookup(e.segments, elapsed, 0, tuple_size(e.segments) - 1)

        if mode == :state and function_exported?(e.stepper, :interpolate_state, 2),
          do: e.stepper.interpolate_state(segment, elapsed),
          else: e.stepper.interpolate(segment, elapsed)
    end
  end

  defp state(e, epoch, {[r | _], [v | _]}), do: state(e, epoch, {r, v})

  defp state(e, epoch, {r, v}),
    do: {:ok, %{e.final | position_km: r, velocity_km_s: v, epoch: epoch}}

  defp lookup(segments, _, i, i), do: elem(segments, i)

  defp lookup(segments, t, lo, hi) do
    mid = div(lo + hi, 2)

    if t <= elem(elem(segments, mid), 1),
      do: lookup(segments, t, lo, mid),
      else: lookup(segments, t, mid + 1, hi)
  end
end
