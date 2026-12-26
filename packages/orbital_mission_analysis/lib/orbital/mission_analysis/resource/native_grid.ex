defmodule Orbital.MissionAnalysis.Resource.NativeGrid do
  @moduledoc false
  alias Orbital.MissionAnalysis.Native.KernelV11, as: Kernel
  alias Orbital.MissionAnalysis.Support.SampleMesh
  alias Orbital.Foundation.{Pointing, Quaternion}
  alias Orbital.Attitude.Motion

  # A phase owns a half-open translated interval. Clipped source clocks
  # and segments extending into a neighbour stay on Motion.at_epoch.
  def pose(%{replay_identity: {:motion, origin, p, phases}} = s, frame) do
    plan = %{"source_epoch_s" => origin, "phases" => phases}
    start = p["starts_after_s"]
    stop = p["ends_after_s"]
    velocity = p["angular_velocity_inertial_deg_s"]
    acceleration = p["angular_acceleration_inertial_deg_s2"]

    cond do
      p["source_phase"] != nil or Motion.phase_at_epoch(plan, s.start) !== p or
        s.start < origin + start or s.stop > origin + stop ->
        :phase_clock

      Enum.all?(velocity ++ acceleration, &(&1 == 0)) ->
        q = Motion.at_epoch(plan, s.start).quaternion
        pointing = Pointing.new!(frame, q)
        {:fixed, pointing.quaternion}

      true ->
        command =
          {origin * 1.0, start * 1.0, stop * 1.0, Quaternion.new!(p["quaternion_wxyz"]),
           vector(velocity), vector(acceleration)}

        {:moving, command}
    end
  end

  def pose(_, _), do: :activity
  defp vector([x, y, z]), do: {x * 1.0, y * 1.0, z * 1.0}

  def build(segments, boundaries, step, limit) do
    integer_edges = Enum.filter(boundaries, &is_integer/1)
    edges = for t <- boundaries, into: <<>>, do: <<t::float-native>>

    result =
      Enum.reduce_while(segments, {%{}, 0, 0}, fn s, {counts, n, width} ->
        span = {s.start * 1.0, s.stop * 1.0, step * 1.0}

        # The interval cap also applies before rounded ticks are suppressed.
        stats =
          if ceil((s.stop - s.start) / step) > limit, do: :limit, else: Kernel.stats(span, edges)

        case stats do
          :limit ->
            {:halt, :limit}

          nil ->
            {:halt, nil}

          {k, _} when k + n > limit ->
            {:halt, :limit}

          {k, w} ->
            w =
              if w > width and integer_width?(s, integer_edges, step) do
                SampleMesh.epochs(s.start, s.stop, step, boundaries, :resource)
                |> Stream.chunk_every(2, 1, :discard)
                |> Enum.reduce(0, fn [a, b], old -> max(old, b - a) end)
              else
                w
              end

            {:cont, {Map.put(counts, {s.start, s.stop}, {span, k}), n + k, max(width, w)}}
        end
      end)

    case result do
      nil ->
        nil

      :limit ->
        {:unknown, "resource_interval_limit_exceeded"}

      {counts, n, width} ->
        {:ok,
         %{
           segments: segments,
           edges: edges,
           boundaries: boundaries,
           counts: counts,
           requested: n,
           width: width
         }}
    end
  end

  # A float-only grid cannot distinguish the term type of a tied maximum.
  # Recheck only segments with integer ticks or two mandatory integer edges.
  defp integer_width?(s, edges, step) do
    (is_integer(s.start) and is_integer(step)) or
      Enum.count([s.start, s.stop | edges], &(is_integer(&1) and &1 >= s.start and &1 <= s.stop)) >=
        2
  end
end
