defmodule Orbital.Attitude.Aem do
  @moduledoc "CCSDS 504.0-B-2 quaternion and spatial angular velocity exchange."
  alias Orbital.Attitude.{Profile, Hermite}
  alias Orbital.Ccsds.{Adm.Segment, Aem, Header}
  alias Orbital.Ccsds.Epoch, as: Text
  alias Orbital.Foundation.{Epoch, Frame}

  @frames %{
    Frame.earth_inertial_j2000() => {"EARTH", "EME2000"},
    Frame.gcrf() => {"EARTH", "GCRF"},
    Frame.moon_icrf() => {"MOON", "ICRF"},
    Frame.moon_eme2000() => {"MOON", "EME2000"}
  }
  def export(p, source, opts) do
    step = Keyword.fetch!(opts, :step_s)
    unless is_number(step) and step > 0, do: raise(ArgumentError, "positive AEM cadence required")
    {center, ref} = Map.fetch!(@frames, p.frame)

    header = %Header{
      version: "2.0",
      creation_date: Keyword.fetch!(opts, :creation_date),
      originator: Keyword.fetch!(opts, :originator)
    }

    meta = %{
      "OBJECT_ID" => Keyword.fetch!(opts, :object_id),
      "OBJECT_NAME" => Keyword.fetch!(opts, :object_name),
      "CENTER_NAME" => center,
      "REF_FRAME_A" => ref,
      "REF_FRAME_B" => "SC_BODY_1",
      "TIME_SYSTEM" => String.upcase(Atom.to_string(p.time_scale)),
      "ATTITUDE_TYPE" => "QUATERNION/ANGVEL",
      "ANGVEL_FRAME" => "REF_FRAME_A"
    }

    blocks = Enum.flat_map(p.segments, &intervals/1)

    Enum.reduce_while(blocks, {:ok, []}, fn {a, b}, {:ok, acc} ->
      n = ceil((b - a) / step)
      if n > 1_000_000, do: raise(ArgumentError, "AEM block exceeds sample limit")
      ts = Enum.map(0..(n - 1), &(a + &1 * step)) |> Enum.take_while(&(&1 < b))
      ts = ts ++ [b]

      case Profile.evaluate_many(p, source, ts) do
        {:ok, rows} ->
          grid =
            Enum.zip_with(ts, rows, fn t, k -> {t, k.quaternion, k.angular_velocity_deg_s} end)

          case Hermite.spacing(grid) do
            :ok -> :ok
            {:error, reason} -> throw({:aem_spacing, reason})
          end

          samples =
            Enum.zip_with(ts, rows, fn t,
                                       %{
                                         quaternion: {w, x, y, z},
                                         angular_velocity_deg_s: {i, j, k}
                                       } ->
              # KVN allows sixteen significant digits. Quantize at the exchange boundary.
              fields =
                Enum.map([x, y, z, w, i, j, k], fn n ->
                  Orbital.Ccsds.Number.read(Orbital.Ccsds.Number.format(n), nil, "attitude")
                end)

              List.to_tuple([Text.format(Epoch.new!(t, p.time_scale)) | fields])
            end)

          m =
            Map.merge(meta, %{
              "START_TIME" => elem(hd(samples), 0),
              "STOP_TIME" => elem(List.last(samples), 0)
            })

          {:cont, {:ok, [%Segment{metadata: m, samples: samples} | acc]}}

        error ->
          {:halt, error}
      end
    end)
    |> case do
      {:ok, blocks} ->
        Aem.encode(%Aem{header: header, segments: Enum.reverse(blocks)},
          format: Keyword.get(opts, :format, :kvn)
        )

      error ->
        error
    end
  catch
    {:aem_spacing, reason} -> {:error, reason}
  end

  defp intervals(%{kind: :motion} = s) do
    cuts =
      for phase <- s.plan["phases"],
          t = s.start + phase["ends_after_s"],
          t > s.start and t < s.stop,
          do: t

    [s.start | cuts ++ [s.stop]]
    |> Enum.uniq()
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.map(&List.to_tuple/1)
  end

  defp intervals(s), do: [{s.start, s.stop}]

  def decode(bytes) do
    with {:ok, %Aem{header: %{version: "2.0"}, segments: [first | _] = blocks}} <-
           Aem.decode(bytes) do
      meta = first.metadata

      {frame, _} =
        Enum.find(@frames, fn {_, pair} -> pair == {meta["CENTER_NAME"], meta["REF_FRAME_A"]} end) ||
          raise ArgumentError, "unsupported AEM frame"

      scale = meta["TIME_SYSTEM"]
      {:ok, system} = Text.resolve_scale(scale)

      segments =
        Enum.map(blocks, fn block ->
          m = block.metadata
          keys = ~w(OBJECT_ID OBJECT_NAME CENTER_NAME REF_FRAME_A REF_FRAME_B TIME_SYSTEM)

          unless Map.take(meta, keys) == Map.take(m, keys) and m["REF_FRAME_B"] == "SC_BODY_1" and
                   m["ATTITUDE_TYPE"] == "QUATERNION/ANGVEL" and
                   m["ANGVEL_FRAME"] == "REF_FRAME_A" and
                   m["START_TIME"] == elem(hd(block.samples), 0) and
                   m["STOP_TIME"] == elem(List.last(block.samples), 0),
                 do: raise(ArgumentError, "unsupported AEM convention")

          rows =
            Enum.map(block.samples, fn {date, x, y, z, w, i, j, k} ->
              {:ok, epoch} = Text.to_epoch(date, scale)
              {Epoch.to_seconds(epoch), {w, x, y, z}, {i, j, k}}
            end)

          case Hermite.spacing(rows) do
            :ok -> Profile.sampled(rows)
            {:error, reason} -> throw({:aem_spacing, reason})
          end
        end)

      {:ok, Profile.new!(frame, system, segments)}
    else
      {:ok, _} -> {:error, :unsupported_aem}
      error -> error
    end
  rescue
    _ in [ArgumentError, MatchError] -> {:error, :unsupported_aem}
  catch
    {:aem_spacing, reason} -> {:error, reason}
  end
end
