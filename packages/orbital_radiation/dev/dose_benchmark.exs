# Set RADIATION_DATA and SHIELDOSE_DATA as for the integration tests.
Code.require_file("../test/support/orbit.ex", __DIR__)
alias Orbital.Radiation.{Dose, Mission, Orbit, Spectrum, TrappedFlux}
alias Orbital.Foundation.Epoch

median = fn label, n, f ->
  f.()
  xs = for _ <- 1..n, do: elem(:timer.tc(f), 0)
  IO.puts("#{label} median #{Enum.at(Enum.sort(xs), div(n, 2))} µs")
end

measure = fn label, f ->
  {time, value} = :timer.tc(f)
  IO.puts("#{label} #{time / 1.0e6} s")
  value
end

root = System.fetch_env!("SHIELDOSE_DATA")
p = File.read!(Path.join(root, "protbas2.dat"))
e = File.read!(Path.join(root, "elbrbas2.dat"))
parse = fn -> Dose.tables!(p, e) end
tables = measure.("first parse", parse)
median.("parse", 51, parse)
depths = for i <- 0..70, do: 0.05 * 400 ** (i / 70)

prepare = fn detector ->
  Dose.prepare!(tables, depth_unit: :mm_al, depths: depths, detector: detector)
end

for det <- [
      :aluminum,
      :graphite,
      :silicon,
      :air,
      :bone,
      :caf2,
      :gaas,
      :lif,
      :sio2,
      :tissue,
      :water
    ] do
  median.("prepare #{det}", 11, fn -> prepare.(det) end)
end

m = prepare.(:silicon)
year = Orbit.source(:leo, 365)

phase = %{
  label: :leo,
  source: year,
  electron: Orbit.model(:ae8max),
  proton: Orbit.model(:ap8min),
  step_s: 60
}

{ae, ap} = Mission.fluence(%{phase | source: Orbit.source(:leo)})
sources = [%{label: :ae, fluence: ae}, %{label: :ap, fluence: ap}]
median.("fold both", 1001, fn -> Dose.fold(m, sources) end)

# Segment independent samples below the packed cell bound. Adjacent
# intervals share one endpoint, so no trapezoid is lost or repeated.
baseline =
  measure.("independent year", fn ->
    for species <- [:electron, :proton] do
      es = Mission.energies(species)

      totals =
        for start <- 0..364//61, reduce: List.duplicate(0.0, length(es)) do
          acc ->
            segment = %{
              year
              | start: Epoch.new!(start * 86400, :tai),
                stop: Epoch.new!(min(start + 61, 365) * 86400, :tai)
            }

            f = TrappedFlux.sample(phase[species], segment, es, step_s: 60) |> Spectrum.fluence()
            Enum.zip_with(acc, f.bins, fn v, b -> v + b.differential_fluence end)
        end

      %{label: species, species: species, energies_mev: es, differential_fluence: totals}
    end
    |> then(&Dose.fold(m, &1))
  end)

result = measure.("paired year including fold", fn -> Mission.dose(m, [phase]) end)

for g <- Map.keys(result.dose_rad) do
  err =
    Enum.zip_with(result.dose_rad[g].total, baseline.dose_rad[g].total, fn a, b ->
      abs(a - b) / max(abs(b), 1.0e-100)
    end)

  IO.puts("#{g} maximum relative difference #{Enum.max(err)}")
end

# Hold the inertial source fixed when comparing exact and batched frames.
alias Orbital.Astro.EarthOrientation.Parameters
alias Orbital.Foundation.Frame
{:ok, p} = Parameters.new(Map.new(Parameters.fields(), &{&1, 0.0}))
inertial = %{phase | source: Orbit.source(:leo, 365, Frame.gcrf())}

[exact, batch] =
  for {label, policy} <- [{"exact", {:iers, p, :exact}}, {"batch", p}] do
    job = Map.put(inertial, :earth_orientation, policy)
    Mission.dose(m, [%{job | source: Orbit.source(:leo, 1, Frame.gcrf())}])

    {elapsed, dose} =
      for(_ <- 1..3, do: :timer.tc(fn -> Mission.dose(m, [job]) end))
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.at(1)

    IO.puts("GCRF #{label} median #{elapsed / 1.0e6} s")
    dose.dose_rad
  end

for {geometry, reference} <- exact do
  errors =
    Enum.zip_with(reference.total, batch[geometry].total, fn x, y ->
      abs(x - y) / max(abs(x), 1.0e-100)
    end)

  IO.puts("GCRF #{geometry} maximum relative difference #{Enum.max(errors)}")
end
