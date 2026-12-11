defmodule Orbital.Astro.Propagators.Numerical.DenseEphemeris do
  @moduledoc "Finite, indexed DOP853 step polynomials with post-impulse boundary states."
  alias Orbital.Astro.Propagators.Numerical.DOP853
  defstruct [:segments, :jumps, :final, :origin, :duration]

  @doc false
  def assumptions(%{retained: _, controller: %{settings: %{retain_steps: limit}}} = c)
      when limit > 0 do
    jumps = Map.new(c.jumps, fn {t, y} -> {(c.origin + t) * 1.0, y} end)

    %{
      dense_ephemeris: %__MODULE__{
        segments: c.retained |> Enum.reverse() |> List.to_tuple(),
        jumps: jumps,
        final: c.state,
        origin: c.origin,
        duration: c.duration
      }
    }
  end

  def assumptions(_), do: %{}

  def at(e, t) when t >= e.origin and t <= e.origin + e.duration do
    cond do
      t == e.final.epoch.seconds_since_j2000 ->
        {:ok, e.final}

      y = Map.get(e.jumps, t * 1.0) ->
        state(e, t, y)

      true ->
        elapsed = t - e.origin
        segment = lookup(e.segments, elapsed, 0, tuple_size(e.segments) - 1)
        state(e, t, DOP853.interpolate(segment, elapsed))
    end
  end

  def at(_, _), do: {:unknown, :outside_state_source_coverage}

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
