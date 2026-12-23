defmodule Orbital.OrbitData.TrajectoryProvider do
  @moduledoc "Single-segment UTC OEM source. Only aligned subdivisions of the source cubic are admitted."
  alias Orbital.Astro.Trajectory.{Provider, Hermite}
  alias Orbital.Foundation.{Epoch, Frame, StateVector}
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

  defp sample(%{metadata: m, samples: samples}, ctx, times, text) do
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

    states =
      Enum.map(samples, fn row ->
        if tuple_size(row) not in [7, 10], do: Provider.reject!(:invalid_oem_sample)

        StateVector.new!(
          {elem(row, 1), elem(row, 2), elem(row, 3)},
          {elem(row, 4), elem(row, 5), elem(row, 6)},
          epoch(elem(row, 0)),
          frame
        )
      end)

    if length(states) < 2, do: Provider.reject!(:oem_coverage)
    [first, second | _] = states
    last = List.last(states)
    stop = Epoch.add(ctx.epoch, ctx.duration)

    if Epoch.diff(ctx.epoch, first.epoch) < 0 or Epoch.diff(stop, last.epoch) > 0 or
         Epoch.diff(ctx.epoch, epoch(m["USEABLE_START_TIME"] || m["START_TIME"])) < 0 or
         Epoch.diff(stop, epoch(m["USEABLE_STOP_TIME"] || m["STOP_TIME"])) > 0,
       do: Provider.reject!(:oem_coverage)

    h = Epoch.diff(second.epoch, first.epoch)
    spacing = ticks(second.epoch, first.epoch)

    unless h > 0 and
             Enum.all?(Enum.chunk_every(states, 2, 1, :discard), fn [a, b] ->
               ticks(b.epoch, a.epoch) == spacing
             end),
           do: Provider.reject!(:oem_gap)

    offset = ticks(ctx.epoch, first.epoch)
    step = ticks(Epoch.add(ctx.epoch, ctx.step), ctx.epoch)

    unless step > 0 and rem(spacing, step) == 0 and rem(offset, step) == 0,
      do: Provider.reject!(:oem_grid)

    nodes = List.to_tuple(states)

    result =
      Enum.map(times, fn t ->
        instant = Epoch.add(ctx.epoch, t)
        i = min(div(ticks(instant, first.epoch), spacing), tuple_size(nodes) - 2)
        a = elem(nodes, i)
        b = elem(nodes, i + 1)
        dt = Epoch.diff(instant, a.epoch)

        cond do
          instant == a.epoch -> a
          instant == b.epoch -> b
          dt > 0 and dt < h -> Hermite.sample(a, b, dt, h, instant)
          true -> Provider.reject!(:oem_grid)
        end
      end)

    {:ok, result,
     %{
       "source_sha256" => Orbital.Artifact.Encoding.sha256_hex(text),
       "source_step_s" => h,
       "frame" => m["REF_FRAME"],
       "object_id" => m["OBJECT_ID"]
     }}
  end

  defp ticks(a, b) do
    {s, fs} = Epoch.diff_exact(a, b)
    s * 1_000_000_000_000_000 + fs
  end
end
