# ERL_FLAGS='+S 1:1' mix run dev/avoidance_benchmark.exs
Code.require_file("avoidance_fixture.exs", __DIR__)
alias Orbital.Conjunction.Avoidance
alias Avoidance.{Sensitivity, Verify, Search}
input = Map.delete(AvoidanceFixture.input(10), :directions)
input = %{input | window_s: {input.reference_s - 200, input.reference_s + 200}}
input = if "pc3d" in System.argv(), do: Map.put(input, :pc3d, true), else: input
{prep, c} = :timer.tc(fn -> Avoidance.prepare(input) end)
IO.inspect(prep, label: "nominal preparation us")
epochs = Enum.map(c.burns_s, &Sensitivity.epoch(c, &1))
ray = Sensitivity.ray(c, hd(epochs), {0, 1, 0})

{us, _} =
  :timer.tc(fn ->
    for i <- 1..100_000, reduce: 0.0 do
      sum -> sum + Sensitivity.evaluate(ray, rem(i, 1000) * 0.00001).pc
    end
  end)

IO.inspect(1.0e11 / us, label: "linear points/s")

measurements =
  for epoch <- epochs, dir <- c.directions do
    {us, {row, _}} = :timer.tc(fn -> Search.run(c, epoch, dir) end)
    {row.status, us, row.evaluations}
  end

for {status, rows} <- Enum.group_by(measurements, &elem(&1, 0)) do
  IO.inspect(
    {status, length(rows), Enum.sum(for {_, us, _} <- rows, do: us) / length(rows) / 1000,
     Enum.sum(for {_, _, n} <- rows, do: n) / length(rows)},
    label: "status, rays, mean ms, mean trials"
  )
end

for s <- [0.5, 2, 5, 10] do
  for epoch <- [hd(epochs), Enum.at(epochs, 5), List.last(epochs)] do
    est = Sensitivity.evaluate(Sensitivity.ray(c, epoch, {0, 1, 0}), s)
    {actual, _, _} = Verify.trial(c, epoch, {0, 1, 0}, s, c.scenario.duration_s)

    IO.inspect(
      {s, epoch.time, est.miss_km, actual.miss_km, abs(est.miss_km / actual.miss_km - 1)},
      label: "m/s, epoch, linear km, actual km, relative error"
    )
  end
end

stop = input.reference_s + 86400

long =
  Avoidance.prepare(%{input | scenario: %{input.scenario | duration_s: stop}, impact_s: [stop]})

times =
  for t <- long.burns_s, dir <- [{0, 1, 0}, {0, -1, 0}] do
    epoch = Sensitivity.epoch(long, t)
    {us, {%{status: :feasible}, _}} = :timer.tc(fn -> Search.run(long, epoch, dir) end)
    us
  end

IO.inspect(Enum.sum(times) / length(times) / 1000,
  label: "mean ms per bracketed ray with one-day impact horizon"
)
