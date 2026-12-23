defmodule Orbital.Attitude.Profile do
  @moduledoc """
  Ordered, contiguous spacecraft attitude. Epochs are seconds since J2000 in
  the declared scale. A law's key selects a batch source returning ordered
  geometry maps, each with a state and optional scene, targets or acceleration.
  The final endpoint is included. Interior boundaries belong to the next segment.
  """
  alias Orbital.Attitude.{Derivatives, Hermite, Law, Motion}
  alias Orbital.Foundation.{Epoch, Frame, Quaternion}
  @enforce_keys [:frame, :time_scale, :segments]
  defstruct @enforce_keys

  def new!(%Frame{} = frame, scale, [_ | _] = segments) do
    unless scale in Epoch.scales() and Enum.all?(segments, &(&1.start < &1.stop)) and
             Enum.all?(Enum.chunk_every(segments, 2, 1, :discard), fn [a, b] ->
               a.stop == b.start
             end),
           do: raise(ArgumentError, "expected a contiguous attitude timeline")

    %__MODULE__{frame: frame, time_scale: scale, segments: segments}
  end

  def law(a, b, %Law{order: 2} = law, key), do: law(a, b, law, key, nil)

  def law(a, b, %Law{} = law, key, h)
      when (is_number(h) and h > 0) or (law.order == 2 and is_nil(h)),
      do: %{start: a, stop: b, kind: :law, law: law, key: key, h: h}

  def hold(a, b, q), do: %{start: a, stop: b, kind: :hold, quaternion: Quaternion.new!(q)}

  def motion(plan),
    do: %{
      start: plan["source_epoch_s"],
      stop: plan["destination_epoch_s"],
      kind: :motion,
      plan: plan
    }

  def sampled(rows),
    do: %{
      start: elem(hd(rows), 0),
      stop: elem(List.last(rows), 0),
      kind: :sampled,
      spans: Hermite.prepare(rows)
    }

  @doc "Ordered node epochs of a sampled segment."
  def sample_epochs(%{kind: :sampled, spans: rows}), do: Hermite.epochs(rows)

  def body_rate(%{quaternion: q, angular_velocity_deg_s: w}),
    do: Quaternion.rotate(Quaternion.inverse(q), w)

  def evaluate(p, source, t), do: one(p, source, t, false)
  def reference(p, source, t), do: one(p, source, t, true)

  defp one(p, source, t, accel) do
    with {:ok, [row]} <- walk(p.segments, [t], p, source, accel, []), do: {:ok, row}
  end

  def evaluate_many(p, source, times), do: many(p, source, times, false)
  def reference_many(p, source, times), do: many(p, source, times, true)

  defp many(p, source, times, accel) do
    unless Enum.all?(Enum.chunk_every(times, 2, 1, :discard), fn [a, b] -> a <= b end),
      do: raise(ArgumentError, "epochs must be sorted")

    walk(p.segments, times, p, source, accel, [])
  end

  defp walk(_, [], _, _, _, acc), do: {:ok, Enum.reverse(acc)}
  defp walk([], _, _, _, _, _), do: {:unknown, :outside_profile}
  defp walk([s | _], [t | _], _, _, _, _) when t < s.start, do: {:unknown, :outside_profile}

  defp walk([s | rest], ts, p, source, accel, acc) do
    {times, later} = Enum.split_while(ts, &(&1 < s.stop or (rest == [] and &1 == s.stop)))

    with {:ok, rows} <- batch(s, times, p, source, accel),
         do: walk(rest, later, p, source, accel, Enum.reverse(rows, acc))
  end

  defp batch(_, [], _, _, _), do: {:ok, []}

  defp batch(%{kind: :law, law: %{fixed: q}}, ts, _, _, _) when is_tuple(q),
    do: {:ok, List.duplicate(stationary(q), length(ts))}

  defp batch(%{kind: :law, law: %{order: 2}} = s, ts, p, source, _) do
    with {:ok, inputs} <- Map.fetch!(source, s.key).(ts) do
      direct(s.law, p, ts, inputs, [])
    end
  end

  defp batch(%{kind: :law} = s, ts, p, source, accel) do
    stencil = Enum.flat_map(ts, &Derivatives.epochs(s.law, &1, s.h, accel))
    ordered = increasing?(stencil)
    epochs = if ordered, do: stencil, else: Enum.sort(Enum.uniq(stencil))

    with {:ok, inputs} <- Map.fetch!(source, s.key).(epochs),
         true <- length(inputs) == length(epochs) do
      resolve = fn t, %{state: state} = input ->
        validate!(p, t, state)

        Law.resolve(s.law, state, input)
      end

      # Separated stencils consume the source once in order. Only overlapping
      # stencils need an epoch index to share evaluations.
      {cache, fetch} =
        if ordered do
          {inputs,
           fn t, [input | rest] ->
             {status, value} = resolve.(t, input)
             {status, value, rest}
           end}
        else
          values = Map.new(Enum.zip(epochs, inputs), fn {t, input} -> {t, resolve.(t, input)} end)

          {values,
           fn t, cache ->
             {status, value} = Map.fetch!(cache, t)
             {status, value, cache}
           end}
        end

      Enum.reduce_while(ts, {:ok, [], cache}, fn t, {:ok, rows, c} ->
        case Derivatives.sample(s.law, t, s.h, accel, c, fetch) do
          {:ok, row, next} -> {:cont, {:ok, [row | rows], next}}
          {status, reason, _} -> {:halt, {status, reason}}
        end
      end)
      |> case do
        {:ok, rows, _} -> {:ok, Enum.reverse(rows)}
        error -> error
      end
    else
      false -> {:unknown, :incomplete_geometry}
      error -> error
    end
  end

  defp batch(s, ts, _, _, _), do: {:ok, Enum.map(ts, &at(s, &1))}

  defp validate!(p, t, state) do
    if not Frame.compatible?(p.frame, state.frame) or state.epoch.scale != p.time_scale or
         Epoch.to_seconds(state.epoch) != t,
       do: raise(ArgumentError, "source frame or epoch mismatch")
  end

  defp direct(_, _, [], [], rows), do: {:ok, Enum.reverse(rows)}

  defp direct(law, p, [t | ts], [%{state: state} = input | inputs], rows) do
    validate!(p, t, state)

    with {:ok, row} <- Law.resolve(law, state, input),
         do: direct(law, p, ts, inputs, [row | rows])
  end

  defp direct(_, _, _, _, _), do: {:unknown, :incomplete_geometry}

  defp increasing?([a, b | ts]), do: a < b and increasing?([b | ts])
  defp increasing?(_), do: true

  def at(%{kind: :motion, plan: plan}, t), do: Motion.at_epoch(plan, t)
  def at(%{kind: :hold, quaternion: q}, _), do: stationary(q)
  def at(%{kind: :sampled, spans: spans}, t), do: Hermite.at(spans, t)

  defp stationary(q),
    do: %{
      quaternion: q,
      angular_velocity_deg_s: {0.0, 0.0, 0.0},
      angular_acceleration_deg_s2: {0.0, 0.0, 0.0}
    }
end
