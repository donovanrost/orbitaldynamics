defmodule Orbital.Astro.FrameTransform.Batch do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.{CIPTable, Native, Parameters, Timeline}
  alias Orbital.Astro.FrameTransform.{Prepared, Tree}
  alias Orbital.Foundation.{Epoch, Frame}
  @itrf Frame.itrf()
  @gcrf Frame.gcrf()
  @eme Frame.earth_inertial_j2000()
  @chunk 4096

  def run(points, {scale, times}, from, to, %Timeline{cip: %CIPTable{}, packed: packed} = tl)
      when is_binary(times) and (is_binary(points) or points == :matrices) and is_tuple(packed) do
    inverse = from == @itrf
    celestial = if inverse, do: to, else: from

    cond do
      celestial not in [@gcrf, @eme] or (not inverse and to != @itrf) ->
        {:error, {:unsupported_frame_pair, 0}}

      scale not in Epoch.scales() ->
        {:error, {:invalid_time_scale, 0}}

      true ->
        code = Map.get(%{utc: 0, tai: 1, tt: 2}, scale, 3)
        opts = {code, celestial == @eme, inverse, points == :matrices, tl.predicted == :reject}
        ctx = {tl, scale, from, to, opts}
        chunks(times, points, ctx, 0, [])
    end
  end

  def run(_, _, _, _, %Timeline{cip: :exact}), do: {:error, {:prepared_timeline_required, 0}}
  def run(_, _, _, _, _), do: {:error, {:invalid_batch, 0}}

  defp chunks(<<>>, points, _, _, acc) when points in [<<>>, :matrices],
    do: {:ok, IO.iodata_to_binary(Enum.reverse(acc))}

  defp chunks(times, points, {tl, _, _, _, opts} = ctx, index, acc) do
    n = min(@chunk, div(byte_size(times), 16))
    n = if points == :matrices, do: n, else: min(n, div(byte_size(points), 24))

    if n == 0 do
      {:error, {:invalid_batch_length, index}}
    else
      <<ts::binary-size(^n * 16), rest::binary>> = times

      {xs, tail} =
        if points == :matrices,
          do: {<<>>, :matrices},
          else:
            {binary_part(points, 0, n * 24),
             binary_part(points, n * 24, byte_size(points) - n * 24)}

      fun = if n <= 128, do: &Native.small/4, else: &Native.batch/4

      result =
        case tl.source do
          %Parameters{ut1_tai: offset} when not is_nil(offset) -> nil
          _ -> fun.(tl.packed, ts, xs, opts)
        end

      case result || resolve(ts, xs, ctx, index, []) do
        {:error, _} = err -> err
        output -> chunks(rest, tail, ctx, index + n, [output | acc])
      end
    end
  end

  # The scalar resolver retains historical UTC, relativistic scales, UT1
  # inversion and detailed EOP diagnostics. Replay only the exceptional chunk.
  defp resolve(<<>>, _, _, _, acc), do: Enum.reverse(acc)

  defp resolve(
         <<s::signed-native-64, fs::signed-native-64, rest::binary>>,
         xs,
         {tl, scale, from, to, _} = ctx,
         i,
         acc
       ) do
    e = %Epoch{scale: scale, seconds: s, femtoseconds: fs}

    with true <- Epoch.valid?(e),
         {:ok, tr} <- Tree.prepare(from, to, e, tl),
         {:ok, out, tail} <- encode(tr, xs) do
      resolve(rest, tail, ctx, i + 1, [out | acc])
    else
      false -> {:error, {:invalid_epoch, i}}
      {:error, reason} -> {:error, {reason, i}}
    end
  end

  defp encode(%{matrix: {a, b, c}}, <<>>), do: {:ok, [pack(a), pack(b), pack(c)], <<>>}

  defp encode(tr, <<x::float-native, y::float-native, z::float-native, tail::binary>>) do
    {:ok, pack(Prepared.position(tr, {x, y, z})), tail}
  rescue
    ArithmeticError -> {:error, :non_finite_position}
  end

  defp encode(_, _), do: {:error, :non_finite_position}
  defp pack({x, y, z}), do: <<x::float-native, y::float-native, z::float-native>>
end
