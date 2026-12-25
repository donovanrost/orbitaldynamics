defmodule Orbital.OrbitData.TrajectoryProvider do
  @moduledoc "Single-segment UTC OEM source. Only aligned subdivisions of the source cubic are admitted."
  alias Orbital.Astro.Trajectory.{Provider, Hermite}
  alias Orbital.Foundation.{Epoch, Frame, StateVector}
  alias Orbital.Ccsds.Oem.History
  @behaviour Provider

  @impl true
  def initial_state?, do: false

  @impl true
  def evaluate(%{"source" => text} = spec, ctx, times)
      when map_size(spec) == 1 and is_binary(text) do
    with {:ok, message} <- Orbital.Ccsds.Oem.decode(text) do
      case message.segments do
        [segment] -> sample(segment, ctx, times, text)
        _ -> {:error, :oem_segment_count}
      end
    end
  end

  def evaluate(_, _, _), do: {:error, :invalid_oem}

  defp epoch(text), do: Provider.require_ok!(Orbital.Ccsds.Epoch.to_epoch(text, "UTC"))

  defp sample(%{metadata: m, states: samples}, ctx, times, text) do
    frame =
      case {Map.get(ctx, :source_center, :earth), m["CENTER_NAME"], m["REF_FRAME"]} do
        {:earth, "EARTH", label} when label in ["EME2000", "J2000"] ->
          Frame.earth_inertial_j2000()

        {:moon, "MOON", label} when label in ["ICRF", "EME2000"] ->
          Provider.require_ok!(Orbital.Ccsds.Frame.resolve(label, "MOON"))

        {:earth, "EARTH", _} ->
          Provider.reject!(:unsupported_oem_frame)

        {:moon, "MOON", _} ->
          Provider.reject!(:unsupported_oem_frame)

        _ ->
          Provider.reject!(:unsupported_origin)
      end

    if m["TIME_SYSTEM"] != "UTC", do: Provider.reject!(:unsupported_time_scale)

    unless {m["INTERPOLATION"], m["INTERPOLATION_DEGREE"]} in [{nil, nil}, {"HERMITE", 3}],
      do: Provider.reject!(:unsupported_oem_interpolation)

    first = label(samples, 0)
    if samples.count < 2, do: Provider.reject!(:oem_coverage)
    second = label(samples, 1)
    spacing = ticks(second, first)
    # Visit even off-bracket labels. A conversion error takes precedence
    # over coverage and grid errors, just as in a full state projection.
    {last, uniform} =
      Enum.reduce(2..(samples.count - 1)//1, {second, true}, fn i, {prior, uniform} ->
        current = label(samples, i)
        {current, uniform and ticks(current, prior) == spacing}
      end)

    stop = Epoch.add(ctx.epoch, ctx.duration)

    if Epoch.diff(ctx.epoch, first) < 0 or Epoch.diff(stop, last) > 0 or
         Epoch.diff(ctx.epoch, epoch(m["USEABLE_START_TIME"] || m["START_TIME"])) < 0 or
         Epoch.diff(stop, epoch(m["USEABLE_STOP_TIME"] || m["STOP_TIME"])) > 0,
       do: Provider.reject!(:oem_coverage)

    h = Epoch.diff(second, first)
    unless h > 0 and uniform, do: Provider.reject!(:oem_gap)

    offset = ticks(ctx.epoch, first)
    step = ticks(Epoch.add(ctx.epoch, ctx.step), ctx.epoch)

    unless step > 0 and rem(spacing, step) == 0 and rem(offset, step) == 0,
      do: Provider.reject!(:oem_grid)

    {result, _} =
      Enum.map_reduce(times, nil, fn t, cache ->
        instant = Epoch.add(ctx.epoch, t)
        i = min(div(ticks(instant, first), spacing), samples.count - 2)
        # A requested subdivision usually shares both nodes with the last
        # query. Retain one bracket, even for dense output on a long arc.
        {_, a, b} =
          bracket =
          case cache do
            {^i, _, _} -> cache
            {j, _, prior} when j + 1 == i -> {i, prior, node(samples, i + 1, frame)}
            _ -> {i, node(samples, i, frame), node(samples, i + 1, frame)}
          end

        dt = Epoch.diff(instant, a.epoch)

        value =
          cond do
            instant == a.epoch -> a
            instant == b.epoch -> b
            dt > 0 and dt < h -> Hermite.sample(a, b, dt, h, instant)
            true -> Provider.reject!(:oem_grid)
          end

        {value, bracket}
      end)

    {:ok, result,
     %{
       "source_sha256" => Orbital.Artifact.Encoding.sha256_hex(text),
       "source_step_s" => h,
       "frame" => m["REF_FRAME"],
       "object_id" => m["OBJECT_ID"]
     }}
  end

  defp label(samples, i) do
    case History.time(samples, i) do
      {:ok, s, fs} -> Epoch.new!(s, fs, :utc)
      {:error, reason} -> Provider.reject!(reason)
      :error -> Provider.reject!(:oem_coverage)
    end
  end

  defp node(samples, i, frame) do
    {:ok, row} = History.fetch(samples, i)

    StateVector.new!(
      {elem(row, 1), elem(row, 2), elem(row, 3)},
      {elem(row, 4), elem(row, 5), elem(row, 6)},
      label(samples, i),
      frame
    )
  end

  defp ticks(a, b) do
    {s, fs} = Epoch.diff_exact(a, b)
    s * 1_000_000_000_000_000 + fs
  end
end
