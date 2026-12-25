defmodule Orbital.Sgp4.Batch do
  @moduledoc """
  Evaluate an object tile on a common absolute UTC grid. The returned states binary holds
  object-major, little-endian float64 x,y,z,vx,vy,vz. Status has one unsigned byte per
  sample in the same order. Failed samples contain six canonical quiet NaNs.
  """
  alias Orbital.Sgp4
  alias Orbital.Sgp4.Native.V2, as: Native
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Astro.FrameTransform
  alias Orbital.Astro.EarthOrientation.{CIPTable, Parameters}
  @gcrf Frame.gcrf()

  def propagate(models, epochs, opts \\ []) when is_list(models) and is_list(epochs) do
    with true <- Enum.all?(models, &match?(%Sgp4{handle: h} when is_reference(h), &1)),
         true <-
           Enum.all?(
             epochs,
             &(Epoch.valid?(&1) and &1.scale == :utc and
                 &1.seconds in -9_223_372_036_854_775_808..9_223_372_036_854_775_807)
           ),
         {:ok, rotations} <-
           rotations(epochs, Keyword.get(opts, :frame, Frame.teme()), opts[:policy]) do
      times =
        for e <- epochs,
            into: <<>>,
            do: <<e.seconds::signed-native-64, e.femtoseconds::signed-native-64>>

      {states, status} = packed(Enum.map(models, & &1.handle), times, rotations)
      {:ok, %{states: states, status: status, shape: {length(models), length(epochs), 6}}}
    else
      false -> {:error, :invalid_batch}
      error -> error
    end
  end

  defp packed([], _, _), do: {<<>>, <<>>}
  defp packed(_, <<>>, _), do: {<<>>, <<>>}

  defp packed(handles, times, rotations) do
    limit = Native.sample_limit()
    count = div(byte_size(times), 16)

    if count * length(handles) <= limit do
      segment(handles, times, rotations) |> binaries()
    else
      packed_tiles(handles, times, rotations, count, limit)
    end
  end

  defp packed_tiles(handles, times, rotations, count, limit) do
    rows = max(1, div(limit, count))

    parts =
      for group <- Enum.chunk_every(handles, rows),
          start <- 0..(count - 1)//limit do
        n = min(limit, count - start)

        segment(
          group,
          binary_part(times, start * 16, n * 16),
          rotation_slice(rotations, start, n)
        )
      end

    parts |> Enum.unzip() |> binaries()
  end

  defp binaries({states, _} = pair) when is_binary(states), do: pair
  defp binaries({states, codes}), do: {IO.iodata_to_binary(states), IO.iodata_to_binary(codes)}

  defp segment(handles, times, rotations) do
    case Native.batch(handles, times, rotations) do
      :split -> split_resonance(handles, times, rotations)
      pair -> pair
    end
  end

  # One epoch fits the native resonance-step budget even at the maximum offset.
  defp split_resonance([handle], times, rotations) when byte_size(times) >= 32 do
    n = div(byte_size(times), 16)
    left = div(n, 2)
    bytes = left * 16
    <<first::binary-size(^bytes), rest::binary>> = times

    join(
      segment([handle], first, rotation_slice(rotations, 0, left)),
      segment([handle], rest, rotation_slice(rotations, left, n - left))
    )
  end

  defp split_resonance([_, _ | _] = handles, times, rotations) do
    {left, right} = Enum.split(handles, div(length(handles), 2))
    join(segment(left, times, rotations), segment(right, times, rotations))
  end

  defp join({a, b}, {c, d}), do: {[a, c], [b, d]}
  defp rotation_slice(<<>>, _, _), do: <<>>
  defp rotation_slice(bytes, start, n), do: binary_part(bytes, start * 96, n * 96)

  # Amortize the nutation series only when the grid pays for the six
  # support knots. UTC ordering also covers reversed and repeated epochs.
  defp grid_policy(epochs, @gcrf, %Parameters{} = p) when length(epochs) >= 16 do
    {a, b} = Enum.min_max_by(epochs, &{&1.seconds, &1.femtoseconds})
    opts = Parameters.time_options(p)

    with true <- b.seconds - a.seconds <= 1800 * (length(epochs) - 12),
         {:ok, first} <- Epoch.convert(a, :tt, opts),
         {:ok, last} <- Epoch.convert(b, :tt, opts),
         {:ok, cip} <- CIPTable.build(Epoch.to_seconds(first), Epoch.to_seconds(last), 3600) do
      {:iers, p, cip}
    else
      _ -> p
    end
  end

  defp grid_policy(_, _, policy), do: policy

  defp rotations(epochs, target, policy) do
    if target == Frame.teme() do
      {:ok, <<>>}
    else
      policy = grid_policy(epochs, target, policy)

      Enum.reduce_while(epochs, {:ok, <<>>}, fn epoch, {:ok, acc} ->
        case FrameTransform.prepare(Frame.teme(), target, epoch, policy) do
          {:ok, r} ->
            {a, b, c} = r.matrix

            bytes =
              for {x, y, z} <- [a, b, c, r.omega],
                  into: <<>>,
                  do: <<x::float-native-64, y::float-native-64, z::float-native-64>>

            {:cont, {:ok, <<acc::binary, bytes::binary>>}}

          error ->
            {:halt, error}
        end
      end)
    end
  end
end
