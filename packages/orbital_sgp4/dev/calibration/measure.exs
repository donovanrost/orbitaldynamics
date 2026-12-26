defmodule Calibration.Measure do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.Series
  alias Orbital.Astro.FrameTransform
  alias Orbital.Foundation.{Epoch, Frame, Vector3}
  alias Orbital.OrbitData.{Catalog, SP3}
  alias Orbital.Sgp4.Batch

  def period(cache, work, job, series) do
    start =
      Epoch.new!(
        Date.diff(Date.from_iso8601!(job["start"]), ~D[2000-01-01]) * 86400 - 43200,
        :gps
      )

    slots = job["days"] * 48
    grid = for index <- 0..(slots - 1), do: Epoch.convert!(Epoch.add(start, index * 1800), :utc)

    {frame_us, rotations} =
      :timer.tc(fn ->
        Enum.map(grid, fn epoch ->
          {:ok, p} = Series.parameters(series, epoch, :reject)
          rotation(epoch, p)
        end)
        |> List.to_tuple()
      end)

    table = :ets.new(:truth, [:set, :private])

    crosscheck = crosscheck(cache, job, series)

    coverage =
      Enum.map(job["truth"], fn name ->
        bytes = File.read!(Path.join(cache, name)) |> :zlib.gunzip()
        {us, {:ok, sp3}} = :timer.tc(SP3, :parse, [bytes])

        true =
          sp3.time_system == "GPS" and sp3.interval_s == 300 and sp3.epoch_count in [288, 289]

        expected =
          case {sp3.agency, sp3.frame} do
            {"GFZ", "IGS20"} -> :geo
            {"ESOC", "ITRF"} -> :meo
          end

        ids =
          for {id, info} <- job["objects"],
              info["group"] == "beidou_geo" == (expected == :geo),
              do: id

        {first, _} = hd(sp3.epochs)
        day = div(first.seconds - start.seconds, 86400)
        true = day in 0..(job["days"] - 1) and first == Epoch.add(start, day * 86400)

        true =
          String.contains?(
            name,
            Calendar.strftime(Date.add(Date.from_iso8601!(job["start"]), day), "%Y%j")
          )

        {time, counts} =
          :timer.tc(fn ->
            sp3.epochs
            |> Enum.take(288)
            |> Enum.take_every(6)
            |> Enum.with_index(day * 48)
            |> Enum.reduce({0, 0, 0}, fn {{_, positions}, index}, acc ->
              r = elem(rotations, index)

              Enum.reduce(ids, acc, fn id, {used, flagged, predicted} = totals ->
                case positions[id] do
                  nil ->
                    totals

                  %{position_km: nil} ->
                    totals

                  %{predicted: true} ->
                    {used, flagged, predicted + 1}

                  %{position_km: pos, manoeuvre: m} ->
                    true = :ets.insert_new(table, {{id, index}, FrameTransform.position(r, pos)})
                    {used + 1, flagged + if(m, do: 1, else: 0), predicted}
                end
              end)
            end)
          end)

        {us, byte_size(bytes), time, {name, Tuple.to_list(counts)}}
      end)

    times = List.to_tuple(grid)

    results =
      Map.new(job["objects"], fn {prn, info} ->
        truth = for i <- 0..(slots - 1), do: :ets.lookup_element(table, {prn, i}, 2, nil)
        rows = satellite(info, work, prn, times, List.to_tuple(truth), start, slots)
        {prn, rows}
      end)

    :ets.delete(table)
    total = fn n -> Enum.sum_by(coverage, &elem(&1, n)) end

    IO.inspect(%{
      start: job["start"],
      frame_s: (frame_us + total.(2)) / 1.0e6,
      parse_mb_s: total.(1) / total.(0)
    })

    %{products: Map.new(coverage, &elem(&1, 3)), objects: results, crosscheck: crosscheck}
  end

  # Independent comparison of the two analysis centres. Derive the reference
  # plane from adjacent GFZ positions in TEME, without using a GP state.
  defp crosscheck(cache, job, series) do
    ids = for {prn, %{"group" => "beidou_geo"}} <- job["objects"], do: prn

    rows =
      for name <- job["checks"], reduce: [] do
        acc ->
          other = String.replace(name, "WUM0MGXFIN", "GBM0MGXRAP")
          true = other in job["truth"]

          [gfz, wum] =
            for file <- [other, name] do
              {:ok, %{time_system: "GPS", frame: "IGS20", interval_s: 300.0, epochs: epochs}} =
                SP3.parse(:zlib.gunzip(File.read!(Path.join(cache, file))))

              epochs
            end

          samples =
            for [{_, _}, {t, _}, _] = triple <- Enum.chunk_every(gfz, 3, 6, :discard),
                {^t, alternate} <- [List.keyfind(wum, t, 0)],
                prn <- ids,
                %{position_km: q, predicted: false} when not is_nil(q) <- [alternate[prn]],
                points =
                  for(
                    {time, map} <- triple,
                    %{position_km: p, predicted: false} when not is_nil(p) <- [map[prn]],
                    do: {time, p}
                  ),
                length(points) == 3 do
              [before, at, after_pos] =
                Enum.map(points, fn {time, p} ->
                  utc = Epoch.convert!(time, :utc)
                  {:ok, params} = Series.parameters(series, utc, :reject)
                  FrameTransform.position(rotation(utc, params), p)
                end)

              utc = Epoch.convert!(t, :utc)
              {:ok, params} = Series.parameters(series, utc, :reject)

              difference(
                at,
                Vector3.subtract(after_pos, before),
                FrameTransform.position(rotation(utc, params), q)
              )
            end

          samples ++ acc
      end

    if rows != [] do
      rms =
        for i <- 0..2,
            do: :math.sqrt(Enum.sum_by(rows, fn v -> elem(v, i) ** 2 end) / length(rows))

      %{samples: length(rows), rms_km: rms}
    end
  end

  def rotation(epoch, parameters) do
    {:ok, r} = FrameTransform.prepare(Frame.itrf(), Frame.teme(), epoch, parameters)
    r
  end

  def catalog(tle) do
    {:ok, s} =
      Catalog.ingest([{"history", tle <> "\n", %{format: :tle, namespace: "SATCAT"}}],
        source: "GP"
      )

    s
  end

  def slots_for(t, slots) when t >= 0 and t < slots * 1800 do
    max(0, ceil(t / 1800) - 336)..min(slots - 1, floor(t / 1800) + 336)
  end

  def day_bin(slot, t) do
    age = (slot * 1800 - t) / 86400
    if age < 0, do: floor(age), else: max(1, ceil(age))
  end

  defp satellite(info, work, prn, times, truth, start, slots) do
    File.open!(Path.join(work, prn <> ".bin"), [:write, :binary, :raw], fn file ->
      info["sets"]
      |> Enum.with_index()
      |> Enum.map(fn {tle, id} ->
        s = catalog(tle)
        %{orbit: {:sgp4, gp}} = Catalog.entry(s, 0)
        true = gp.catalog_number == info["norad"]
        {:ok, a} = Catalog.recovered_axis_km(gp)
        e = gp.eccentricity
        t = Epoch.diff(Epoch.convert!(gp.epoch, :gps), start)
        true = t >= 0 and t < slots * 1800
        first.._//1 = window = slots_for(t, slots)
        epochs = for i <- window, do: elem(times, i)
        {us, states} = :timer.tc(fn -> propagate(s, epochs) end)
        data = residuals(states, truth, first, t, id, [])
        :ok = :file.write(file, data)

        {us, length(epochs),
         [id, t, a * (1 - e) - 6378.135, a * (1 + e) - 6378.135, e, gp.inclination_deg]}
      end)
    end)
  end

  def propagate(s, epochs) do
    {:ok, g} = Batch.grid(epochs)
    {:ok, %{states: data, status: codes}} = Batch.propagate_catalog(Catalog.elements(s), 0..0, g)
    true = codes == :binary.copy(<<0>>, length(epochs))
    data
  end

  defp residuals(<<>>, _, _, _, _, acc), do: Enum.reverse(acc)

  defp residuals(
         <<x::little-float-64, y::little-float-64, z::little-float-64, u::little-float-64,
           v::little-float-64, w::little-float-64, rest::binary>>,
         truth,
         i,
         t,
         id,
         acc
       ) do
    case elem(truth, i) do
      nil ->
        residuals(rest, truth, i + 1, t, id, acc)

      p ->
        day = day_bin(i, t)
        {r, s, n} = difference({x, y, z}, {u, v, w}, p)

        row =
          <<id::little-32, day::little-signed-32, r::little-float-64, s::little-float-64,
            n::little-float-64>>

        residuals(rest, truth, i + 1, t, id, [row | acc])
    end
  end

  def difference(pos, vel, truth) do
    r = unit(pos)
    n = unit(Vector3.cross(pos, vel))
    delta = Vector3.subtract(pos, truth)
    {Vector3.dot(delta, r), Vector3.dot(delta, Vector3.cross(n, r)), Vector3.dot(delta, n)}
  end

  defp unit(v), do: Vector3.scale(v, 1 / Vector3.norm(v))
end
