defmodule Orbital.Events.Crosslink do
  @moduledoc """
  Simultaneous inertial crosslink geometry. See the package README for the
  packed layouts, model and acquisition conventions. All angles use radians.
  """
  alias Orbital.Events.Crosslink.{Model, Native}
  alias Orbital.Foundation.Arguments

  @axes ~w(los_x los_y los_z off_axis_rad paa_x_rad paa_y_rad paa_z_rad az_rad el_rad az_rad_s el_rad_s az_rad_s2 el_rad_s2 sun_rad moon_rad limb_rad sunlit_earth_rad)
  @limits ~w(field travel keyhole az_rate el_rate az_acceleration el_acceleration paa sun moon limb)
  @columns ~w(time_s range_km range_rate_km_s light_ab_s light_ba_s doppler_ab doppler_ba paa_rad)a ++
             for(end_id <- [:a, :b], name <- @axes, do: String.to_atom("#{end_id}_#{name}")) ++
             [:clearance_km, :blocked]
  @ids [:line_of_sight, :minimum, :maximum] ++
         for(end_id <- [:a, :b], name <- @limits, do: String.to_atom("#{end_id}_#{name}"))
  @doc "Build a checked declaration with optional per-constraint normalization scales."
  def new!(opts) do
    {overrides, opts} = Keyword.pop(opts, :scales, [])
    scales = Map.new(@ids, fn key -> {key, default_scale(key)} end)

    scales =
      Enum.reduce(overrides, scales, fn {id, x}, acc ->
        unless id in @ids, do: raise(ArgumentError, "unknown scale")
        Map.put(acc, id, Arguments.positive!(x, "margin scale"))
      end)

    Map.put(Model.new!(opts), :scales, scales)
  end

  defp default_scale(id) when id in [:line_of_sight, :minimum, :maximum], do: 1000.0
  defp default_scale(id) when id in [:a_paa, :b_paa], do: 1.0e-4
  defp default_scale(id) when id in [:a_az_rate, :a_el_rate, :b_az_rate, :b_el_rate], do: 0.01

  defp default_scale(id)
       when id in [:a_az_acceleration, :a_el_acceleration, :b_az_acceleration, :b_el_acceleration],
       do: 0.001

  defp default_scale(_), do: 1.0

  def columns, do: @columns
  def constraints, do: @ids

  @doc "Pack a uniform list of {pole, Sun position, Moon position} triples. One row is constant."
  def environment(start, step, rows) do
    data =
      for {p, s, m} <- rows, into: <<>> do
        pack([
          Arguments.unit!(p, "pole"),
          Arguments.vector!(s, "sun"),
          Arguments.vector!(m, "moon")
        ])
      end

    if byte_size(data) == 0 or byte_size(data) != 72 * length(rows),
      do: raise(ArgumentError, "invalid environment")

    {Arguments.number!(start, "start", -1.0e15, 1.0e15), Arguments.positive!(step, "step"), data}
  end

  @doc "Pack tuples of numbers into native-endian doubles."
  def pack(rows),
    do: for(row <- rows, value <- Tuple.to_list(row), into: <<>>, do: <<value::float-native>>)

  @doc "Attach optional packed Cartesian accelerations and sampled poses to Trajectory.Rows."
  def track(rows, acc \\ <<>>, pose \\ <<>>), do: {rows, acc, pose}

  @doc "Evaluate one pair of single-row tracks. Missing angles are nil."
  def sample(model, a, b, sky) do
    {data, values} = Native.sample(model, a, b, sky)
    margins = Enum.zip(@ids, values) |> Map.new() |> Map.reject(fn {_, v} -> is_nil(v) end)

    normalized =
      for id <- @ids, v = Map.get(margins, id), do: {id, v / Map.fetch!(model.scales, id)}

    minimum = normalized |> Enum.map(&elem(&1, 1)) |> Enum.min()

    Map.merge(Map.new(Enum.zip(@columns, data), fn {k, v} -> {k, decode(v)} end), %{
      margins: margins,
      binding: for({id, v} <- normalized, abs(v - minimum) <= 1.0e-12, do: id),
      margin: minimum
    })
  end

  defp names([]), do: [:span]
  defp names(indices), do: Enum.map(indices, &Enum.at(@ids, &1))
  defp decode(-1.0e300), do: nil
  defp decode(v), do: v

  @doc "Read one zero-based row of selected product columns."
  def at(%{columns: data, count: n}, i) when is_integer(i) and i >= 0 and i < n do
    Map.new(data, fn {key, buf} ->
      <<x::float-native>> = binary_part(buf, i * 8, 8)
      {key, decode(x)}
    end)
  end

  @doc "Scan matching tracks in overlapping chunks, then apply acquisition across the joined edges."
  def scan(model, {rows, _, _} = a, {other, _, _} = b, sky, opts \\ []) do
    opts =
      Keyword.validate!(opts, [
        :reacquisition_s,
        acquisition_s: 0,
        merge_gap_s: 0,
        columns: [],
        chunk_steps: 8640,
        concurrency: 1,
        time_tolerance_s: 1.0e-6
      ])

    n = div(byte_size(rows), 56)
    step = opts[:chunk_steps]

    unless n >= 2 and byte_size(rows) == 56 * n and byte_size(other) == 56 * n and
             is_integer(step) and step > 0,
           do: raise(ArgumentError, "matching tracks and positive chunk size required")

    tol = Arguments.positive!(opts[:time_tolerance_s], "tolerance")
    keys = if opts[:columns] == :all, do: @columns, else: Enum.uniq(opts[:columns])

    ids =
      Enum.map(keys, fn k ->
        Enum.find_index(@columns, &(&1 == k)) || raise ArgumentError, "invalid column"
      end)

    run = fn i ->
      size = min(step + 1, n - i)

      {pass, edges, buffers} =
        Native.scan(model, slice(a, n, i, size), slice(b, n, i, size), sky, ids, tol)

      {pass, edges,
       if(i == 0, do: buffers, else: Enum.map(buffers, &binary_part(&1, 8, byte_size(&1) - 8)))}
    end

    indices = 0..(n - 2)//step

    parts =
      case opts[:concurrency] do
        1 ->
          Enum.map(indices, run)

        k when is_integer(k) and k > 1 ->
          Task.async_stream(indices, run, max_concurrency: k, timeout: :infinity)
          |> Enum.map(fn {:ok, part} -> part end)

        _ ->
          raise ArgumentError, "positive concurrency required"
      end

    buffers = parts |> Enum.map(&elem(&1, 2)) |> Enum.zip_with(&:erlang.iolist_to_binary/1)
    <<start::float-native, _::binary>> = rows
    <<last::float-native>> = binary_part(rows, (n - 1) * 56, 8)
    edges = Enum.flat_map(parts, &elem(&1, 1))
    edges = if elem(hd(parts), 0), do: [{start, true, []} | edges], else: edges
    edges = if rem(length(edges), 2) == 1, do: edges ++ [{last, false, []}], else: edges
    windows = acquire(Enum.chunk_every(edges, 2), opts)
    %{windows: windows, columns: Map.new(Enum.zip(keys, buffers)), manifest: keys, count: n}
  end

  defp slice({rows, acc, pose}, n, i, size) do
    {binary_part(rows, 56 * i, 56 * size), part(acc, 24, n, i, size), part(pose, 80, n, i, size)}
  end

  defp part(<<>>, _, _, _, _), do: <<>>

  defp part(buf, w, n, i, size) when byte_size(buf) == w * n,
    do: binary_part(buf, w * i, w * size)

  defp part(_, _, _, _, _), do: raise(ArgumentError, "auxiliary track length mismatch")

  defp acquire(intervals, opts) do
    check = fn x -> Arguments.number!(x, "acquisition policy", 0, 1.0e15) end
    first = check.(opts[:acquisition_s])
    again = check.(Keyword.get(opts, :reacquisition_s, first))
    gap = check.(opts[:merge_gap_s])

    {windows, _} =
      Enum.map_reduce(intervals, {nil, false}, fn [{s, true, left}, {e, false, right}],
                                                  {previous, ever} ->
        held = previous != nil and s - previous < gap

        delay =
          cond do
            held -> 0
            ever -> again
            true -> first
          end

        ok = e - s > delay

        window = %{
          start_s: s,
          end_s: e,
          start_binding: names(left),
          end_binding: names(right),
          usable_start_s: if(ok, do: s + delay),
          status:
            cond do
              !ok -> :too_short
              held -> :retained
              true -> :acquired
            end
        }

        {window, {if(ok, do: e), ever or ok}}
      end)

    windows
  end
end
