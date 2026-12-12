defmodule Orbital.Astro.Propagators.Numerical.DenseEphemeris do
  @moduledoc "Finite, indexed DOP853 step polynomials with post-impulse boundary states."
  defstruct [:stepper, :segments, :jumps, :final, :origin, :duration, :final_columns]

  @doc false
  def assumptions(%{retained: _, controller: %{settings: %{retain_steps: limit}}} = c)
      when limit > 0 do
    jumps = Map.new(c.jumps, fn {t, y} -> {(c.origin + t) * 1.0, y} end)

    %{
      dense_ephemeris: %__MODULE__{
        stepper: c.stepper,
        segments: c.retained |> Enum.reverse() |> List.to_tuple(),
        jumps: jumps,
        final: c.state,
        final_columns: Map.get(c, :columns),
        origin: c.origin,
        duration: c.elapsed_s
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
        state(e, t, e.stepper.interpolate(segment, elapsed))
    end
  end

  def at(_, _), do: {:unknown, :outside_state_source_coverage}

  @doc "Returns the row-major augmented matrix at an absolute epoch."
  def stm_at(%{final_columns: nil}, _), do: {:error, :stm_unavailable}

  def stm_at(e, t) when t >= e.origin and t <= e.origin + e.duration do
    columns =
      if t == e.final.epoch.seconds_since_j2000 do
        e.final_columns
      else
        elapsed = t - e.origin

        {[_ | rs], [_ | vs]} =
          Map.get_lazy(e.jumps, t * 1.0, fn ->
            e.stepper.interpolate(
              lookup(e.segments, elapsed, 0, tuple_size(e.segments) - 1),
              elapsed
            )
          end)

        {rs, vs}
      end

    {:ok, Orbital.Astro.Propagators.Numerical.Variational.matrix(columns)}
  end

  def stm_at(_, _), do: {:unknown, :outside_state_source_coverage}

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
