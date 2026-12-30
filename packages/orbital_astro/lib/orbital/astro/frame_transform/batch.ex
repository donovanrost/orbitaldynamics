defmodule Orbital.Astro.FrameTransform.Batch do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.{CIPTable, Native, Parameters, Timeline}
  alias Orbital.Astro.FrameTransform.{Kinematic, Prepared, Tree}
  alias Orbital.Foundation.{Epoch, Frame}
  @itrf Frame.itrf()
  @gcrf Frame.gcrf()
  @eme Frame.earth_inertial_j2000()
  @chunk 4096

  def run(points, epochs, from, to, tl, width \\ 24)

  def run(
        points,
        {scale, times},
        from,
        to,
        %Timeline{cip: %CIPTable{}, packed: packed} = tl,
        width
      )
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
        ctx = {tl, scale, from, to, opts, width}
        chunks(times, points, ctx, 0, [])
    end
  end

  def run(_, _, _, _, %Timeline{cip: :exact}, _), do: {:error, {:prepared_timeline_required, 0}}
  def run(_, _, _, _, _, _), do: {:error, {:invalid_batch, 0}}

  defp chunks(<<>>, points, _, _, acc) when points in [<<>>, :matrices],
    do: {:ok, IO.iodata_to_binary(Enum.reverse(acc))}

  defp chunks(times, points, {tl, scale, from, to, opts, width} = ctx, index, acc) do
    n = min(@chunk, div(byte_size(times), 16))
    n = if points == :matrices, do: n, else: min(n, div(byte_size(points), width))

    if n == 0 do
      {:error, {:invalid_batch_length, index}}
    else
      <<ts::binary-size(^n * 16), rest::binary>> = times

      {xs, tail} =
        if points == :matrices,
          do: {<<>>, :matrices},
          else:
            {binary_part(points, 0, n * width),
             binary_part(points, n * width, byte_size(points) - n * width)}

      result =
        cond do
          width == 48 ->
            fun = if n <= 128, do: &Native.small_states/5, else: &Native.batch_states/5
            route = Kinematic.route(from, to, scale, tl.predicted == :reject, :prepared)
            motion = Kinematic.motion(tl)
            if route && motion != :unsupported, do: fun.(tl.packed, route, motion, ts, xs)

          match?(%Parameters{ut1_tai: offset} when not is_nil(offset), tl.source) ->
            nil

          n <= 128 ->
            Native.small(tl.packed, ts, xs, opts)

          true ->
            Native.batch(tl.packed, ts, xs, opts)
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
         {tl, scale, from, to, _, width} = ctx,
         i,
         acc
       ) do
    e = %Epoch{scale: scale, seconds: s, femtoseconds: fs}

    with true <- Epoch.valid?(e),
         {:ok, tr} <- Tree.scalar(from, to, e, tl),
         {:ok, out, tail} <- encode(tr, xs, width) do
      resolve(rest, tail, ctx, i + 1, [out | acc])
    else
      false -> {:error, {:invalid_epoch, i}}
      {:error, reason} -> {:error, {reason, i}}
    end
  end

  defp encode(%{matrix: {a, b, c}}, <<>>, _), do: {:ok, [pack(a), pack(b), pack(c)], <<>>}

  defp encode(tr, <<x::float-native, y::float-native, z::float-native, tail::binary>>, 24) do
    {:ok, pack(Prepared.position(tr, {x, y, z})), tail}
  rescue
    ArithmeticError -> {:error, :non_finite_position}
  end

  defp encode(
         tr,
         <<x::float-native, y::float-native, z::float-native, u::float-native, v::float-native,
           w::float-native, tail::binary>>,
         48
       ) do
    {r, s} = Prepared.apply(tr, {x, y, z}, {u, v, w})
    {:ok, [pack(r), pack(s)], tail}
  rescue
    ArithmeticError -> {:error, :non_finite_state}
  end

  defp encode(_, _, 48), do: {:error, :non_finite_state}
  defp encode(_, _, _), do: {:error, :non_finite_position}
  defp pack({x, y, z}), do: <<x::float-native, y::float-native, z::float-native>>
end
