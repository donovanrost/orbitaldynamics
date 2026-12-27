Code.require_file("../../orbital_events/dev/crosslink_support.exs", __DIR__)

defmodule OpticalBench do
  alias CrosslinkExample, as: E
  alias Orbital.Events.Crosslink, as: C
  alias Orbital.Link.Optical, as: O

  def model(general, sigma \\ 2.0e-6) do
    beam = if general, do: {:aperture, 0.08, 0.2, 1.1}, else: {:gaussian, 15.0e-6}
    tx = %{power_w: 0.3, beam: beam, efficiencies: %{optics: 0.7}}

    rx = %{
      diameter_m: 0.08,
      obscuration: 0.2,
      efficiencies: %{optics: 0.7},
      signal_efficiencies: %{coupling: 0.8},
      fov_rad: 0.0005,
      filter_nm: 1,
      bodies: %{sun: {0.00465, 300}, moon: {0.0045, 0.01}, earth: 0.1}
    }

    link = %{
      wavelength_m: 1.55e-6,
      bias_rad: 2.0e-6,
      sigma_rad: sigma,
      compensation: if(general, do: {:fixed, 4.0e-5}, else: {:tracking, 0.0001, 0})
    }

    modes =
      for rate <- [1.0e9, 10.0e9],
          do: %{
            channel_bps: rate,
            net_fraction: 0.8,
            detector: :homodyne_bpsk,
            quantum_efficiency: 0.8,
            ber: 1.0e-9,
            coding_db: 0,
            implementation_db: 4
          }

    O.prepare(tx, rx, link, modes, %{
      jitter: if(general, do: {:fade, 1.0e-3}, else: :mean),
      margin_db: 1
    })
  end

  def timed(label, f) do
    {us, v} = :timer.tc(f)
    IO.puts("#{label} #{us / 1.0e6}s")
    v
  end

  def run(items, 1, f), do: Enum.map(items, f)

  def run(items, k, f),
    do:
      Task.async_stream(items, f, max_concurrency: k, timeout: :infinity)
      |> Enum.map(fn {:ok, x} -> x end)

  def evaluate(scan, m, output) do
    for d <- [:ab, :ba], reduce: 0.0 do
      acc ->
        pass = O.evaluate(m, scan, direction: d, columns: output)
        Enum.reduce(pass.windows, acc, fn w, total -> total + w.supported_bits end)
    end
  end

  def columns(m), do: Enum.uniq(O.columns(m, :ab) ++ O.columns(m, :ba))
  # Keep each usable window intact. Duplicate only the grid rows needed to bracket it.
  def split(scan, 1), do: [scan]

  def split(scan, k) do
    step = div(scan.count - 1, k)

    for i <- 0..(k - 1) do
      a = i * step
      b = if i == k - 1, do: scan.count - 1, else: a + step
      ws = Enum.filter(scan.windows, &(&1.start_s >= a * 10 and &1.start_s < b * 10))
      last = Enum.reduce(ws, b, fn w, j -> max(j, ceil(w.end_s / 10)) end)
      n = last - a + 1

      %{
        count: n,
        windows: ws,
        columns:
          Map.new(scan.columns, fn {name, buf} -> {name, binary_part(buf, 8 * a, 8 * n)} end)
      }
    end
  end

  def year(m, general) do
    {sky, a, b} =
      timed("year inputs", fn ->
        {E.sky(365), E.track(E.orbit(0, 0), 365), E.track(E.orbit(1.2, 0.2), 365)}
      end)

    for k <- [1, 8] do
      scan =
        timed("year geometry #{k}", fn ->
          C.scan(E.model(), a, b, sky, columns: columns(m), concurrency: k, acquisition_s: 5)
        end)

      for out <- [:all, []] do
        timed("year #{k} #{inspect(out)}", fn ->
          run(split(scan, k), k, &evaluate(&1, m, out)) |> Enum.sum()
        end)
        |> IO.inspect()
      end

      if k == 1 and "profile" in System.argv() do
        for {label, model, pass, out} <- [
              {"no jitter", model(general, 0), scan, :all},
              {"no windows", m, %{scan | windows: []}, :all},
              {"one column", m, scan, [:margin_db]}
            ] do
          timed(label, fn -> evaluate(pass, model, out) end)
        end
      end
    end
  end

  def fleet(m, general) do
    {sky, fleet} = timed("day inputs", fn -> {E.sky(1), E.fleet()} end)
    pairs = for a <- Map.keys(fleet), b <- Map.keys(fleet), a < b, do: {a, b}
    term = [kind: :fixed, attitude: :rtn, mount: {1, 0, 0, 0}, cone: :math.pi()]
    wide = C.new!(height: 80, maximum: 6500, left: term, right: term)

    for {links, model, out} <- [{E.neighbors(), E.model(), :all}, {pairs, wide, []}],
        k <- [1, 8],
        not general or out == :all do
      totals =
        Enum.reduce(Enum.chunk_every(links, 100), {0, 0, 0, 0.0}, fn batch, {g, b, n, bits} ->
          {dt, scans} =
            :timer.tc(fn ->
              run(batch, k, fn {a, z} ->
                C.scan(model, fleet[a], fleet[z], sky, columns: columns(m), acquisition_s: 5)
              end)
            end)

          {us, amount} = :timer.tc(fn -> run(scans, k, &evaluate(&1, m, out)) |> Enum.sum() end)
          {g + dt, b + us, n + Enum.sum(Enum.map(scans, &length(&1.windows))), bits + amount}
        end)

      IO.inspect(totals,
        label: "pairs #{length(links)} workers #{k} geometry us, budget us, windows, bits"
      )
    end
  end
end

IO.inspect(System.schedulers_online(), label: "schedulers")
general = "general" in System.argv()
m = OpticalBench.timed("prepare", fn -> OpticalBench.model(general) end)
unless "day" in System.argv(), do: OpticalBench.year(m, general)
unless "year" in System.argv(), do: OpticalBench.fleet(m, general)
