defmodule Orbital.Astro.Propagators.Numerical.DenseEphemeris do
  @moduledoc "Finite, indexed DOP853 step polynomials with one-sided impulse boundary states."
  defstruct [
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
    jumps = Map.new(c.jumps, fn {t, y} -> {(c.origin + t) * 1.0, y} end)

    %{
      dense_ephemeris: %__MODULE__{
        stepper: c.stepper,
        segments: c.retained |> Enum.reverse() |> List.to_tuple(),
        jumps: jumps,
        switch_limits:
          Map.new(Map.get(c, :switch_limits, []), fn {t, y} -> {c.origin + t, y} end),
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

  def at(e, t, side)
      when t >= e.origin and t <= e.origin + e.duration and side in [:left, :right] do
    case sample(e, t, side) do
      :final -> {:ok, e.final}
      y -> state(e, t, y)
    end
  end

  def at(_, _, _), do: {:unknown, :outside_state_source_coverage}

  @doc "Samples the row-major augmented matrix, optionally at the left limit of an impulse."
  def stm_at(e, t, side \\ :right)
  def stm_at(%{final_columns: nil}, _, _), do: {:error, :stm_unavailable}

  def stm_at(e, t, side)
      when t >= e.origin and t <= e.origin + e.duration and side in [:left, :right] do
    columns =
      case sample(e, t, side) do
        :final -> e.final_columns
        {[_ | rs], [_ | vs]} -> {rs, vs}
      end

    {:ok, Orbital.Astro.Propagators.Numerical.Variational.matrix(columns)}
  end

  def stm_at(_, _, _), do: {:unknown, :outside_state_source_coverage}

  defp sample(e, t, side) do
    case Map.get(e.jumps, t * 1.0) || Map.get(e.switch_limits, t * 1.0) do
      {left, _} when side == :left ->
        left

      {_, right} ->
        right

      nil when t == e.final.epoch.seconds_since_j2000 ->
        :final

      nil ->
        elapsed = t - e.origin
        e.stepper.interpolate(lookup(e.segments, elapsed, 0, tuple_size(e.segments) - 1), elapsed)
    end
  end

  defp state(e, t, {[r | _], [v | _]}), do: state(e, t, {r, v})

  defp state(e, t, {r, v}),
    do:
      {:ok,
       %{
         e.final
         | position_km: r,
           velocity_km_s: v,
           epoch: %{e.final.epoch | seconds_since_j2000: t}
       }}

  defp lookup(segments, _, i, i), do: elem(segments, i)

  defp lookup(segments, t, lo, hi) do
    mid = div(lo + hi, 2)

    if t <= elem(elem(segments, mid), 1),
      do: lookup(segments, t, lo, mid),
      else: lookup(segments, t, mid + 1, hi)
  end
end
