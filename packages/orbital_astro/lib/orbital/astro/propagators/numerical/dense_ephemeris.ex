defmodule Orbital.Astro.Propagators.Numerical.DenseEphemeris do
  @moduledoc "Finite, indexed DOP853 step polynomials with one-sided impulse boundary states."
  alias Orbital.Foundation.Epoch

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

  @doc false
  def assumptions(%{retained: _, controller: %{settings: %{retain_steps: limit}}} = c)
      when limit > 0 do
    %{
      dense_ephemeris: %__MODULE__{
        stepper: c.stepper,
        segments: c.retained |> Enum.reverse() |> List.to_tuple(),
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
      case sample(e, elapsed, side) do
        :final -> {:ok, e.final}
        y -> state(e, epoch, y)
      end
    end
  end

  def at(_, _, _), do: {:unknown, :outside_state_source_coverage}

  @doc "Samples the row-major augmented matrix, optionally at the left limit of an impulse."
  def stm_at(e, t, side \\ :right)
  def stm_at(%{final_columns: nil}, _, _), do: {:error, :stm_unavailable}

  def stm_at(e, t, side) when side in [:left, :right] do
    with {:ok, elapsed, _} <- coordinate(e, t) do
      columns =
        case sample(e, elapsed, side) do
          :final -> e.final_columns
          {[_ | rs], [_ | vs]} -> {rs, vs}
        end

      {:ok, Orbital.Astro.Propagators.Numerical.Variational.matrix(columns)}
    end
  end

  def stm_at(_, _, _), do: {:unknown, :outside_state_source_coverage}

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

  defp sample(e, elapsed, side) do
    case Map.get(e.jumps, elapsed * 1.0) || Map.get(e.switch_limits, elapsed * 1.0) do
      {left, _} when side == :left ->
        left

      {_, right} ->
        right

      nil when elapsed == e.duration ->
        :final

      nil ->
        e.stepper.interpolate(lookup(e.segments, elapsed, 0, tuple_size(e.segments) - 1), elapsed)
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
