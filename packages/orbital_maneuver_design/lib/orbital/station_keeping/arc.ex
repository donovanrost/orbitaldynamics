defmodule Orbital.ManeuverDesign.StationKeeping.Arc do
  @moduledoc false
  alias Orbital.Astro.Environment.BodyFrame
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Astro.Propagators.Numerical
  alias Numerical.{DOP853, DenseEphemeris}
  alias Orbital.Foundation.BracketedRoot
  alias Orbital.ManeuverDesign.Goal

  def coast(%{integrator: {DOP853, opts}} = base, duration, burns \\ []) do
    scenario = %{base.scenario | maneuvers: burns, duration_s: duration}
    opts = Keyword.put_new(opts, :retain_steps, 65_536)

    with {:ok, arc} <- Numerical.propagate_at(scenario, base.forces, {DOP853, opts}, [duration]),
         %{dense_ephemeris: dense} <- arc.assumptions do
      {:ok, dense}
    else
      {:error, _} = e -> e
      _ -> {:error, :dense_ephemeris_required}
    end
  end

  def state(arc, t) do
    case DenseEphemeris.at(arc, arc.origin + t) do
      {:ok, s} -> s
      other -> throw({:arc_error, other})
    end
  end

  def value(s, q, mu) do
    case Goal.value(s, q, mu) do
      {:ok, v} -> v
      {:error, r} -> throw({:arc_error, r})
    end
  end

  def mean(arc, start, period, n, fun) do
    if start < 0 or start + period > arc.duration + 1.0e-8,
      do: throw({:arc_error, :outside_mean_window})

    Enum.reduce(0..n, 0.0, fn j, sum ->
      t = start + period * j / n
      sum + fun.(state(arc, min(t, arc.duration))) * if j in [0, n], do: 0.5, else: 1.0
    end) / n
  end

  def window(arc, start, period, n) do
    for j <- 0..n do
      {state(arc, min(start + period * j / n, arc.duration)), if(j in [0, n], do: 0.5, else: 1.0)}
    end
  end

  def average(samples, n, fun) do
    Enum.reduce(samples, 0.0, fn {state, w}, total -> total + w * fun.(state) end) / n
  end

  # Consecutive one-revolution windows share an endpoint.
  def first_crossing(arc, period, n, fun, threshold) do
    if arc.duration >= period do
      last = arc.duration - period
      at = fn t -> mean(arc, t, period, n, fun) - threshold end
      initial = at.(0.0)

      if initial <= 0 do
        0.0
      else
        grid(last, period)
        |> Enum.drop(1)
        |> Enum.reduce_while({0.0, initial}, fn t, prev ->
          y = at.(t)
          if y <= 0, do: {:halt, root(at, prev, {t, y})}, else: {:cont, {t, y}}
        end)
        |> case do
          {_, _} -> nil
          t -> t
        end
      end
    end
  end

  def root_tolerance_s, do: 1.0e-4

  def root(fun, a, b) do
    case BracketedRoot.solve(&{:ok, fun.(&1)}, a, b, %{
           root_tolerance_s: root_tolerance_s(),
           root_max_iterations: 64
         }) do
      {:ok, _, _, t, _, _, _} -> t
      {:error, r} -> throw({:arc_error, r})
    end
  end

  def grid(duration, _) when duration == 0, do: [0.0]

  def grid(duration, step) do
    for j <- 0..ceil(duration / step), do: min(j * step, duration)
  end

  def prepare_frame(frame, base) do
    matches =
      Enum.all?(base.forces, fn
        {Orbital.Astro.ForceModels.GravityField, opts} -> opts[:body_frame] == frame
        _ -> true
      end)

    if matches,
      do: BodyFrame.prepare(frame, base.scenario.initial_state.epoch),
      else: {:error, :body_frame_mismatch}
  end

  def geographic(s, frame) do
    with {:ok, {m, _, _, _}} <-
           BodyFrame.at(frame, Orbital.Foundation.Epoch.to_seconds(s.epoch), nil) do
      {x, y, z} = Matrix.rotate(m, s.position_km)
      {:math.atan2(y, x), :math.atan2(z, :math.sqrt(x * x + y * y))}
    else
      {:error, r} -> throw({:arc_error, r})
    end
  end

  def wrap(x), do: :math.atan2(:math.sin(x), :math.cos(x))
end
