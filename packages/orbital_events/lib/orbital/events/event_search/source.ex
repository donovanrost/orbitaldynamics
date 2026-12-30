defmodule Orbital.Events.EventSearch.Source do
  @moduledoc "Finite, explicitly framed state source for opt-in event searches."
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Trajectory}
  alias Orbital.Foundation.Arguments
  alias Orbital.Artifact.JsonSafety
  @enforce_keys [:sampler, :start, :stop, :frame, :provenance]
  defstruct @enforce_keys ++ [anchors: nil]

  def new!(sampler, %Epoch{} = start, %Epoch{} = stop, %Frame{} = frame, provenance)
      when is_function(sampler, 1) and is_map(provenance) do
    Arguments.number!(Epoch.to_seconds(start), "source start", -1.0e12, 1.0e12)
    Arguments.number!(Epoch.to_seconds(stop), "source end", -1.0e12, 1.0e12)

    unless start.scale in Orbital.Events.EventTiming.supported_time_scales() and
             start.scale == stop.scale and
             Epoch.to_seconds(stop) > Epoch.to_seconds(start),
           do:
             raise(
               ArgumentError,
               "state source requires ordered finite coverage in one explicit scale"
             )

    %__MODULE__{
      sampler: sampler,
      start: start,
      stop: stop,
      frame: frame,
      provenance: JsonSafety.normalize_input!(provenance, "event source provenance")
    }
  end

  alias Orbital.Astro.Propagators.Numerical.DenseEphemeris

  def interpolation(%Trajectory{assumptions: %{dense_ephemeris: %DenseEphemeris{}}}), do: :dop853
  def interpolation(%Trajectory{}), do: :cubic_hermite

  @doc "Construct a bounded event source from retained adaptive integration steps."
  def from_dense!(%DenseEphemeris{} = e) do
    first = Epoch.new!(e.origin, e.final.epoch.scale)

    new!(&DenseEphemeris.at(e, &1), first, e.final.epoch, e.final.frame, %{
      "evaluation" => "dop853_continuous_extension",
      "step_count" => DenseEphemeris.step_count(e),
      "discontinuities_s" => Enum.sort(Map.keys(e.jumps))
    })
  end

  def from_trajectory!(%Trajectory{assumptions: %{dense_ephemeris: e}}, interpolation: :dop853),
    do: from_dense!(e)

  # Explicit cubic-Hermite interpolation of sampled position/velocity.
  def from_trajectory!(%Trajectory{states: states}, opts) do
    unless opts == [interpolation: :cubic_hermite],
      do: raise(ArgumentError, "explicit interpolation: :cubic_hermite required")

    unless is_list(states) and length(states) in 2..10000,
      do: raise(ArgumentError, "2..10000 state anchors required")

    first = hd(states)
    last = List.last(states)

    source =
      new!(fn _ -> {:error, :uninitialized} end, first.epoch, last.epoch, first.frame, %{
        "evaluation" => "cubic_hermite_sample_interpolant",
        "anchor_count" => length(states),
        "limits" =>
          "root timing is relative to interpolated states, not independently propagated truth"
      })

    Enum.reduce(states, nil, fn state, previous ->
      validate!(source, state, Epoch.to_seconds(state.epoch))
      t = Epoch.to_seconds(state.epoch)

      if previous != nil and t <= previous,
        do: raise(ArgumentError, "event source anchors must strictly increase")

      t
    end)

    anchors = List.to_tuple(states)

    sampler = fn t ->
      i = index(anchors, t, 0, tuple_size(anchors) - 1)
      a = elem(anchors, i)
      b = elem(anchors, min(i + 1, tuple_size(anchors) - 1))

      state =
        cond do
          t == Epoch.to_seconds(a.epoch) -> a
          t == Epoch.to_seconds(b.epoch) -> b
          true -> interpolate(a, b, t)
        end

      {:ok, state}
    end

    %{source | sampler: sampler, anchors: anchors}
  end

  def at(%__MODULE__{} = s, t),
    do: Orbital.Events.EventSearch.Context.state(s, t, fn -> evaluate(s, t) end)

  defp evaluate(s, t) do
    if t < Epoch.to_seconds(s.start) or t > Epoch.to_seconds(s.stop) do
      {:unknown, :outside_state_source_coverage}
    else
      # A sub-femtosecond float near the origin must map to the same
      # sampler input when a nested detector queries the returned epoch.
      t = if abs(t) < 8, do: Epoch.to_seconds(Epoch.new!(t, s.start.scale)), else: t

      case s.sampler.(t) do
        {:ok, %StateVector{} = state} ->
          validate!(s, state, t)
          {:ok, state}

        {:unknown, _} = unknown ->
          unknown

        {:error, _} = error ->
          error

        _ ->
          raise ArgumentError, "invalid event state-source result"
      end
    end
  end

  @doc false
  def window(source, first, last, samples) do
    first = max(first, Epoch.to_seconds(source.start))
    last = min(last, Epoch.to_seconds(source.stop))

    if first <= last do
      %{
        frame: source.frame,
        starts_at: grid_epoch(source, first),
        ends_at: grid_epoch(source, last),
        samples: samples
      }
    end
  end

  # A projected grid second can identify an exact split anchor. Reconstructing
  # it from the float can move the converted TT epoch outside a closed table.
  defp grid_epoch(source, t) do
    cond do
      t == Epoch.to_seconds(source.start) ->
        source.start

      t == Epoch.to_seconds(source.stop) ->
        source.stop

      source.anchors != nil ->
        anchors = source.anchors
        i = index(anchors, t, 0, tuple_size(anchors) - 1)
        epoch = elem(anchors, i).epoch
        if t == Epoch.to_seconds(epoch), do: epoch, else: Epoch.new!(t, source.start.scale)

      true ->
        Epoch.new!(t, source.start.scale)
    end
  end

  def describe(s),
    do: %{
      "coverage" => %{
        "starts_at_s" => Epoch.to_seconds(s.start),
        "ends_at_s" => Epoch.to_seconds(s.stop)
      },
      "time_scale" => Atom.to_string(s.start.scale),
      "frame" => %{
        "name" => Atom.to_string(s.frame.name),
        "center" => Atom.to_string(s.frame.center),
        "orientation" => Atom.to_string(s.frame.orientation)
      },
      "provenance" => s.provenance
    }

  defp validate!(s, state, t) do
    unless Frame.compatible?(s.frame, state.frame) and state.epoch.scale == s.start.scale and
             (Epoch.to_seconds(state.epoch) == t or state.epoch == Epoch.new!(t, s.start.scale)),
           do: raise(ArgumentError, "state source returned incompatible frame, scale or epoch")

    Arguments.vector!(state.position_km, "event state position")
    Arguments.vector!(state.velocity_km_s, "event state velocity")
  end

  defp index(_states, _t, lo, hi) when hi - lo <= 1, do: lo

  defp index(states, t, lo, hi) do
    mid = div(lo + hi, 2)

    if Epoch.to_seconds(elem(states, mid).epoch) <= t,
      do: index(states, t, mid, hi),
      else: index(states, t, lo, mid)
  end

  defp interpolate(a, b, t) do
    dt = Epoch.diff(b.epoch, a.epoch)
    u = (t - Epoch.to_seconds(a.epoch)) / dt
    Orbital.Events.Hermite.at_fraction(a, b, dt, u, Epoch.new!(t, a.epoch.scale))
  end
end
