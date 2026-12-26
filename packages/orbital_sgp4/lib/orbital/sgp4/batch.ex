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
    defstruct @enforce_keys ++ [:tai, sources: %{}]
  end

  @doc """
  Prepare UTC epochs and frame transformations once for all object tiles.
  Supply `catalog: Catalog.elements(snapshot)` to prepare OEM time and frame columns.
  """
  def grid(epochs, opts \\ []) when is_list(epochs) do
    target = Keyword.get(opts, :frame, Frame.teme())

    with true <-
           Enum.all?(
             epochs,
             &(Epoch.valid?(&1) and &1.scale == :utc and
                 &1.seconds in -9_223_372_036_854_775_808..9_223_372_036_854_775_807)
           ),
         policy = grid_policy(epochs, target, opts[:policy]),
         {:ok, rotations} <-
           rotations(epochs, Frame.teme(), target, policy),
         {:ok, tai, sources} <-
           prepare_sources(opts[:catalog], epochs, target, policy, rotations) do
      times =
        for e <- epochs,
            into: <<>>,
            do: <<e.seconds::signed-native-64, e.femtoseconds::signed-native-64>>

      {:ok, %Grid{times: times, rotations: rotations, tai: tai, sources: sources}}
    else
      false -> {:error, :invalid_batch}
      error -> error
    end
  end

  defp prepare_sources(nil, _, _, _, _), do: {:ok, nil, %{}}

  defp prepare_sources(%Elements{ephemerides: table}, _, _, _, _) when map_size(table) == 0,
    do: {:ok, nil, %{}}

  defp prepare_sources(%Elements{ephemerides: table}, epochs, target, policy, teme) do
    frames = for {_, e} <- table, s <- Tuple.to_list(e.segments), uniq: true, do: s.frame

    with {:ok, tai} <- tai_grid(epochs) do
      Enum.reduce_while(frames, {:ok, tai, %{}}, fn f, {:ok, _, sources} ->
        result = if f == Frame.teme(), do: {:ok, teme}, else: rotations(epochs, f, target, policy)

        with {:ok, r} <- result,
             {:ok, ends} <- endpoint_rotations(table, tai, r, f, target, policy) do
          {:cont, {:ok, tai, Map.put(sources, f, {r, ends})}}
        else
          error -> {:halt, error}
        end
      end)
    end
  end

  defp prepare_sources(_, _, _, _, _), do: {:error, :invalid_catalog}

  defp endpoint_rotations(_, _, <<>>, _, _, _), do: {:ok, %{}}

  defp endpoint_rotations(table, tai, rotations, frame, target, policy) do
    times = for <<s::signed-64, fs::64 <- tai>>, do: {s, fs}
    {first, last} = Enum.min_max(times)
    indices = times |> Enum.with_index() |> Map.new()

    ends =
      for {_, e} <- table,
          arc <- Tuple.to_list(e.segments),
          arc.frame == frame,
          t <- [arc.start, arc.stop],
          first <= key(t) and key(t) <= last,
          uniq: true,
          do: t

    Enum.reduce_while(ends, {:ok, %{}}, fn t, {:ok, acc} ->
      result =
        case indices[key(t)] do
          nil ->
            # Inside an inserted second there may be no UTC label.
            epoch =
              case Epoch.convert(t, :utc) do
                {:ok, utc} -> utc
                {:error, _} -> t
              end

            rotations([epoch], frame, target, policy)

          i ->
            {:ok, rotation_slice(rotations, i, 1)}
        end

      case result do
        {:ok, bytes} -> {:cont, {:ok, Map.put(acc, key(t), bytes)}}
        error -> {:halt, error}
      end
    end)
  end

  defp key(t), do: {t.seconds, t.femtoseconds}

  defp tai_grid(epochs) do
    Enum.reduce_while(epochs, {:ok, <<>>}, fn e, {:ok, acc} ->
      case Epoch.convert(e, :tai) do
        {:ok, t} -> {:cont, {:ok, <<acc::binary, t.seconds::signed-64, t.femtoseconds::64>>}}
        error -> {:halt, error}
      end
    end)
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
  Status 250 marks uncovered epochs, 251 invalid OEM results, 252 Cartesian
  rows and 253 invalid elements. Preserve `:breaks` for screening. It maps
  local rows to sorted `{left_index, complete?, pieces}` records. Each piece
  is `{start_fraction, {position, velocity}, stop_fraction, {position, velocity}}`
  in the target frame. Only increasing grid pairs produce records.
  Failed samples retain their slot and contain canonical quiet NaNs.
  """
  def propagate_catalog(block, rows, grid, opts \\ [])

  def propagate_catalog(
        %Elements{version: 1, data: data, ephemerides: table},
        first..last//1,
        %Grid{} = g,
        opts
      )
      when is_binary(data) and rem(byte_size(data), 96) == 0 and first >= 0 and last >= first - 1 and
             last < div(byte_size(data), 96) do
    with {:ok, _, {gravity, mode}} <- Sgp4.init_options(opts) do
      config = {1, gravity, mode}

      if map_size(table) == 0 or first > last or g.times == <<>> do
        run({config, data, first}, last - first + 1, g)
      else
        mixed(table, config, data, first, last, g)
      end
    end
  end

  def propagate_catalog(_, _, _, _), do: {:error, :invalid_batch}

  defp mixed(table, config, data, first, last, g) do
    oem = for i <- first..last, e = table[i], do: {i, e}

    ready =
      Enum.all?(oem, fn {_, e} ->
        Enum.all?(Tuple.to_list(e.segments), &Map.has_key?(g.sources, &1.frame))
      end)

    if ready do
      {start, parts, breaks} =
        Enum.reduce(oem, {first, [], %{}}, fn {i, e}, {start, parts, breaks} ->
          parts = gp_run(config, data, start, i, g, parts)
          {states, codes, indices} = interpolate(e, g)
          breaks = if indices == [], do: breaks, else: Map.put(breaks, i - first, indices)
          {i + 1, [{states, codes} | parts], breaks}
        end)

      {states, codes} =
        gp_run(config, data, start, last + 1, g, parts)
        |> Enum.reverse()
        |> Enum.unzip()
        |> binaries()

      result = %{
        states: states,
        status: codes,
        shape: {last - first + 1, div(byte_size(g.times), 16), 6}
      }

      {:ok, if(map_size(breaks) == 0, do: result, else: Map.put(result, :breaks, breaks))}
    else
      {:error, :missing_ephemeris_grid}
    end
  end

  defp gp_run(_, _, i, i, _, parts), do: parts

  defp gp_run(config, data, start, stop, g, parts) do
    {:ok, tile} = run({config, data, start}, stop - start, g)
    [{tile.states, tile.status} | parts]
  end

  defp interpolate(e, g) do
    count = div(byte_size(g.tai), 16)
    limit = Native.sample_limit()

    # Overlap one node so every adjacent pair belongs to exactly one NIF call.
    chunks =
      for offset <- 0..(count - 1)//(limit - 1), offset == 0 or offset < count - 1 do
        n = min(count - offset, limit)

        arcs =
          for s <- Tuple.to_list(e.segments) do
            batches = for b <- Tuple.to_list(s.states.batches), do: {b.stride, b.data}
            span = {key(s.start), key(s.stop)}
            {r, ends} = g.sources[s.frame]

            rotations =
              {rotation_slice(r, offset, n), Map.get(ends, key(s.start), <<>>),
               Map.get(ends, key(s.stop), <<>>)}

            {span, s.nodes, s.method == :hermite, s.times, s.states.size, batches, rotations}
          end

        {states, codes, records} =
          Native.ephemeris(arcs, binary_part(g.tai, offset * 16, n * 16))

        skip = if offset == 0, do: 0, else: 1

        {{binary_part(states, skip * 48, (n - skip) * 48), binary_part(codes, skip, n - skip)},
         for({i, complete, pieces} <- records, do: {i + offset, complete, pieces})}
      end

    {pairs, breaks} = Enum.unzip(chunks)
    {states, codes} = Enum.unzip(pairs)
    {states, codes, List.flatten(breaks)}
  end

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

  defp rotations(epochs, source, target, policy) do
    if target == source do
      {:ok, <<>>}
    else
      Enum.reduce_while(epochs, {:ok, <<>>}, fn epoch, {:ok, acc} ->
        case FrameTransform.prepare(source, target, epoch, policy) do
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
