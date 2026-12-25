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
  alias Orbital.OrbitData.Catalog.Elements
  @gcrf Frame.gcrf()

  defmodule Grid do
    @moduledoc "Reusable UTC times and prepared rotations from Orbital.Sgp4.Batch.grid/2."
    @enforce_keys [:times, :rotations]
    defstruct @enforce_keys
  end

  @doc "Prepare the UTC epochs and frame transformations once for all object tiles."
  def grid(epochs, opts \\ []) when is_list(epochs) do
    with true <-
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

      {:ok, %Grid{times: times, rotations: rotations}}
    else
      false -> {:error, :invalid_batch}
      error -> error
    end
  end

  def propagate(models, epochs_or_grid, opts \\ [])

  def propagate(models, epochs, opts) when is_list(models) and is_list(epochs) do
    with {:ok, g} <- grid(epochs, opts), do: propagate(models, g)
  end

  def propagate(models, %Grid{} = g, []) when is_list(models) do
    if Enum.all?(models, &match?(%Sgp4{handle: h} when is_reference(h), &1)),
      do: run(Enum.map(models, & &1.handle), length(models), g),
      else: {:error, :invalid_batch}
  end

  def propagate(_, %Grid{}, _), do: {:error, :invalid_batch}

  @doc """
  Propagate a contiguous ascending range of zero-based catalog rows on a prepared grid.
  Accepts the same gravity and mode options as `Orbital.Sgp4.init/2`.
  Status 252 marks Cartesian rows, 253 invalid elements.
  Failed samples retain their slot and contain canonical quiet NaNs.
  """
  def propagate_catalog(block, rows, grid, opts \\ [])

  def propagate_catalog(%Elements{version: 1, data: data}, first..last//1, %Grid{} = g, opts)
      when is_binary(data) and rem(byte_size(data), 96) == 0 and first >= 0 and last >= first - 1 and
             last < div(byte_size(data), 96) do
    with {:ok, _, {gravity, mode}} <- Sgp4.init_options(opts) do
      run({{1, gravity, mode}, data, first}, last - first + 1, g)
    end
  end

  def propagate_catalog(_, _, _, _), do: {:error, :invalid_batch}

  defp run(source, rows, %Grid{times: times, rotations: rotations})
       when is_binary(times) and rem(byte_size(times), 16) == 0 and is_binary(rotations) and
              (rotations == <<>> or byte_size(rotations) == 6 * byte_size(times)) do
    count = div(byte_size(times), 16)
    limit = Native.sample_limit()

    {states, status} =
      cond do
        rows == 0 or count == 0 -> {<<>>, <<>>}
        rows * count <= limit -> segment(source, rows, times, rotations) |> binaries()
        true -> packed_tiles(source, rows, times, rotations, count, limit)
      end

    {:ok, %{states: states, status: status, shape: {rows, count, 6}}}
  end

  defp run(_, _, _), do: {:error, :invalid_batch}

  defp groups({config, data, first}, rows, size) do
    for i <- 0..(rows - 1)//size, do: {{config, data, first + i}, min(size, rows - i)}
  end

  defp groups(handles, _, size), do: Enum.map(Enum.chunk_every(handles, size), &{&1, length(&1)})

  defp packed_tiles(source, rows, times, rotations, count, limit) do
    parts =
      for {group, nrows} <- groups(source, rows, max(1, div(limit, count))),
          start <- 0..(count - 1)//limit do
        n = min(limit, count - start)

        segment(
          group,
          nrows,
          binary_part(times, start * 16, n * 16),
          rotation_slice(rotations, start, n)
        )
      end

    parts |> Enum.unzip() |> binaries()
  end

  defp binaries({states, _} = pair) when is_binary(states), do: pair
  defp binaries({states, codes}), do: {IO.iodata_to_binary(states), IO.iodata_to_binary(codes)}

  defp segment(source, rows, times, rotations) do
    result =
      case source do
        {config, data, first} -> Native.catalog(config, data, first, rows, times, rotations)
        handles -> Native.batch(handles, times, rotations)
      end

    case result do
      :split -> split_resonance(source, rows, times, rotations)
      pair -> pair
    end
  end

  # One epoch fits the native resonance-step budget even at the maximum offset.
  defp split_resonance(source, 1, times, rotations) when byte_size(times) >= 32 do
    n = div(byte_size(times), 16)
    left = div(n, 2)
    bytes = left * 16
    <<first::binary-size(^bytes), rest::binary>> = times

    join(
      segment(source, 1, first, rotation_slice(rotations, 0, left)),
      segment(source, 1, rest, rotation_slice(rotations, left, n - left))
    )
  end

  defp split_resonance(source, rows, times, rotations) when rows > 1 do
    mid = div(rows, 2)

    {left, right} =
      case source do
        {config, data, first} -> {source, {config, data, first + mid}}
        handles -> Enum.split(handles, mid)
      end

    join(segment(left, mid, times, rotations), segment(right, rows - mid, times, rotations))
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
