defmodule Orbital.Conjunction.Avoidance.Sensitivity do
  @moduledoc false
  alias Orbital.Astro.{LocalOrbitalFrame, StateCovariance.ManeuverPrior}
  alias Orbital.Foundation.{Matrix, Maneuver.ImpulsiveBurn}
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Conjunction.{Encounter, Covariance}
  alias Orbital.Conjunction.Avoidance.Arc

  def epoch(c, t) do
    s = Arc.state(c.primary, t)
    basis = LocalOrbitalFrame.prepare(s, :rtn, :inertial) |> Arc.take()
    rotation = basis.matrix |> Tuple.to_list() |> Enum.map(&Tuple.to_list/1) |> Matrix.transpose()
    phi = Arc.stm(c.primary, t)

    mapping =
      Matrix.right_solve(Enum.take(Arc.stm(c.primary, c.nominal.time_s), 3), phi) |> Arc.take()

    columns = Matrix.multiply(Enum.map(mapping, &Enum.drop(&1, 3)), rotation)
    %{time: t, state: s, columns: columns, seed: Matrix.multiply(phi, c.pseed)}
  end

  def burn(c, epoch, dir, dv),
    do:
      ImpulsiveBurn.new!(:avoid, epoch.state.epoch, V.scale(dir, dv / 1000), :rtn, isp_s: c.isp_s)

  def prior(burn, {a, b, d, e}),
    do: ManeuverPrior.gates(burn, a / 1000, b, d / 1000, e) |> Arc.take()

  def ray(c, epoch, dir) do
    {a, b, d, e} = c.gates
    unit = burn(c, epoch, dir, 1)
    project = fn params -> Matrix.sandwich(epoch.columns, prior(unit, params)) |> block() end
    n = c.nominal
    base = Covariance.add(block(n.cp), block(n.cs))

    %{
      dr: V.subtract(n.p.position_km, n.s.position_km),
      dv: V.subtract(n.p.velocity_km_s, n.s.velocity_km_s),
      slope: Matrix.mv(epoch.columns, Tuple.to_list(dir)) |> List.to_tuple() |> V.scale(0.001),
      cov: Covariance.add(base, project.({a, 0, d, 0})),
      base: base,
      scale: project.({0, b, 0, e}),
      radius: c.radius_km
    }
  end

  defp block([[a, b, c | _], [_, d, e | _], [_, _, f | _] | _]),
    do: {{a, b, c}, {b, d, e}, {c, e, f}}

  def evaluate(ray, s) do
    {a, b, c} = ray.scale

    cov =
      if s == 0,
        do: ray.base,
        else: Covariance.add(ray.cov, {V.scale(a, s * s), V.scale(b, s * s), V.scale(c, s * s)})

    dr = V.add(ray.dr, V.scale(ray.slope, s))
    p = Encounter.project(dr, ray.dv, cov, ray.radius, :remediate) |> Arc.take()
    {x, y} = p.miss_km
    %{dv_m_s: s, miss_km: :math.sqrt(x * x + y * y), pc: Encounter.probability(p)}
  end
end
