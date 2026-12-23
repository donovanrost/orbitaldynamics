# ERL_FLAGS='+S 1:1' mix run dev/avoidance_mc.exs
Code.require_file("avoidance_fixture.exs", __DIR__)
alias Orbital.Conjunction.Avoidance
alias Avoidance.Sensitivity
alias Orbital.Astro.Propagators.Numerical
alias Orbital.Foundation.{Matrix, Vector3}
c = Avoidance.prepare(AvoidanceFixture.input())
epoch = Sensitivity.epoch(c, hd(c.burns_s))
burn = Sensitivity.burn(c, epoch, {0, 1, 0}, 0.05)
noise = Sensitivity.prior(burn, c.gates)
{:ok, l} = Matrix.psd_factor(noise, 3)
dv = Vector3.subtract(c.nominal.p.velocity_km_s, c.nominal.s.velocity_km_s)
unit = fn v -> Vector3.scale(v, 1 / Vector3.norm(v)) end
u = unit.(Vector3.cross(dv, {1, 0, 0}))
v = unit.(Vector3.cross(dv, u))
projection = Enum.map([u, v], &Tuple.to_list/1)
predicted = Matrix.sandwich(Matrix.multiply(projection, epoch.columns), noise)

propagate = fn command ->
  s = %{c.scenario | maneuvers: [command]}
  {:ok, arc} = Numerical.propagate_at(s, c.forces, c.integrator, [c.nominal.time_s])
  hd(arc.states).position_km
end

base = propagate.(burn)
:rand.seed(:exsss, {17, 42, 28})
n = 8192

samples =
  for _ <- 1..n do
    error = Matrix.mv(l, for(_ <- 1..3, do: :rand.normal())) |> List.to_tuple()
    actual = propagate.(%{burn | delta_v_km_s: Vector3.add(burn.delta_v_km_s, error)})
    Matrix.mv(projection, Tuple.to_list(Vector3.subtract(actual, base)))
  end

[x, y] = Matrix.transpose(samples)

for {axis, series, expected} <- Enum.zip([[:u, :v], [x, y], Matrix.diag(predicted)]) do
  mean = Enum.sum(series) / n
  variance = Enum.sum(Enum.map(series, &((&1 - mean) ** 2))) / (n - 1)
  stderr = expected * :math.sqrt(2 / (n - 1))

  IO.inspect({axis, n, expected, variance, stderr, (variance - expected) / stderr},
    label: "axis, count, predicted and sampled variance km², sampling SE, residual in SE"
  )
end
