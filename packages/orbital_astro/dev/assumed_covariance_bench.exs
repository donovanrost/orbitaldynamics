# ERL_FLAGS='+S 2' mix run dev/assumed_covariance_bench.exs
alias Orbital.Astro.AssumedCovariance

rules = AssumedCovariance.bundled()

for {label, p, a, e, i, t, expected} <- [
      {:polar_hit, 450, 510, 0.001, 90, 4, :ok},
      {:age_miss, 450, 510, 0.001, 90, 8, :unsupported},
      {:envelope_miss, 700, 710, 0.001, 90, 1, :unsupported},
      {:meo_hit, 21500, 21560, 0.001, 55, -6.5, :ok}
    ] do
  {^expected, _} = AssumedCovariance.evaluate(rules, p, a, e, i, t)

  run = fn ->
    Enum.each(1..100_000, fn _ -> AssumedCovariance.evaluate(rules, p, a, e, i, t) end)
  end

  run.()

  samples =
    for _ <- 1..5 do
      :erlang.garbage_collect()
      {us, :ok} = :timer.tc(run)
      us / 100_000
    end

  IO.inspect({label, Enum.at(Enum.sort(samples), 2)}, label: "median microseconds per call")
end
