Code.require_file("measure.exs", __DIR__)
[cache, work] = System.argv()

{:ok, series} =
  Orbital.Astro.EarthOrientation.Series.parse(File.read!(Path.join(work, "c04")),
    format: :eop_c04
  )

for job <- JSON.decode!(File.read!(Path.join(work, "jobs.json"))) do
  dir = Path.join(work, job["start"])
  File.mkdir_p!(dir)
  {us, result} = :timer.tc(Calibration.Measure, :period, [cache, dir, job, series])
  rows = Map.values(result.objects) |> List.flatten()

  IO.inspect(%{
    seconds: us / 1.0e6,
    states_per_s: Enum.sum_by(rows, &elem(&1, 1)) * 1.0e6 / Enum.sum_by(rows, &elem(&1, 0))
  })

  metadata =
    Map.new(result.objects, fn {id, entries} -> {id, Enum.map(entries, &elem(&1, 2))} end)

  File.write!(Path.join(dir, "results.json"), JSON.encode!(%{result | objects: metadata}))
end
