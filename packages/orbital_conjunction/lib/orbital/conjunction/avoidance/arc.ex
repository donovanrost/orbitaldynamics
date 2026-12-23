defmodule Orbital.Conjunction.Avoidance.Arc do
  @moduledoc false
  alias Orbital.Astro.{Scenario, Propagators.Numerical}
  alias Numerical.{DenseEphemeris, Gravity}
  alias Orbital.Conjunction.{Kepler, Covariance}
  alias Orbital.Foundation.{Epoch, Matrix, BracketedRoot}
  alias Orbital.Foundation.Vector3, as: V

  def take({:ok, x}), do: x
  def take({status, reason}) when status in [:error, :unknown], do: throw({:trade, reason})

  def factor({:factor, f}, _) do
    if Matrix.shape?(f, 6, 6), do: f, else: throw({:trade, :invalid_factor})
  end

  def factor(cov, state),
    do: Covariance.full(cov, state) |> take() |> Matrix.psd_factor(6) |> take()

  def reverse(s, dt) do
    {x, _} = Kepler.at(Kepler.prepare(s, Matrix.identity(6)), -dt) |> take()
    x
  end

  def integrate(s, forces, integrator, parameters, offset) do
    result =
      Numerical.propagate_variational_at(s, forces, integrator, [s.duration_s],
        parameters: parameters
      )
      |> take()

    %{
      descriptions: result.trajectory.assumptions.forces,
      dense: Map.fetch!(result.trajectory.assumptions, :dense_ephemeris),
      offset: offset,
      width: 6 + length(parameters)
    }
  end

  def prepare(c) do
    %{scenario: s, secondary: secondary, window_s: {lo, hi}, reference_s: t} = c
    primary = integrate(s, c.forces, c.integrator, [], 0)

    pseed =
      if c.reconstruction == :two_body do
        pullback(primary, t, c.primary_reference, c.primary_covariance)
      else
        factor(c.primary_covariance, s.initial_state)
      end

    start = reverse(secondary, t - lo)
    sec = Scenario.new!(:secondary, s.spacecraft, start, duration_s: hi - lo)
    other = integrate(sec, [{Gravity, [degree: 0]}], c.integrator, [], lo)
    sseed = pullback(other, t, secondary, c.secondary_covariance)
    ctx = Map.merge(c, %{primary: primary, other: other, pseed: pseed, sseed: sseed})
    nominal = encounter(ctx, primary, pseed, nil)
    Map.put(ctx, :nominal, nominal)
  end

  defp pullback(arc, t, reference, cov) do
    check = state(arc, t)

    if V.norm(V.subtract(check.position_km, reference.position_km)) > 1.0e-4 or
         V.norm(V.subtract(check.velocity_km_s, reference.velocity_km_s)) > 1.0e-7,
       do: throw({:trade, :round_trip_failed})

    phi = stm(arc, t)
    f = factor(cov, reference)
    inv = Matrix.right_solve(Matrix.identity(6), phi) |> take()
    seed = Matrix.multiply(inv, f)
    restored = Matrix.multiply(phi, seed)

    for {a, b} <- Enum.zip(f, restored) do
      delta = Matrix.sub(a, b)

      if Matrix.dot(delta, delta) > 1.0e-12 * max(1.0e-24, Matrix.dot(a, a)),
        do: throw({:trade, :covariance_round_trip_failed})
    end

    seed
  end

  defp epoch(arc, t), do: Epoch.add(arc.dense.reference_epoch, t - arc.offset)

  def state(arc, t, side \\ :right)
  def state(%{tail: %{offset: start} = tail}, t, side) when t > start, do: state(tail, t, side)

  def state(arc, t, side),
    do: DenseEphemeris.at(arc.dense, epoch(arc, t), side) |> take()

  def stm(arc, t),
    do: DenseEphemeris.stm_at(arc.dense, epoch(arc, t)) |> take() |> Enum.chunk_every(arc.width)

  def encounter(c, arc, seed, noise) do
    {lo, hi} = c.window_s

    rate = fn t ->
      a = state(arc, t)
      b = state(c.other, t)

      {:ok,
       V.dot(
         V.subtract(a.position_km, b.position_km),
         V.subtract(a.velocity_km_s, b.velocity_km_s)
       )}
    end

    left = take(rate.(lo))
    right = take(rate.(hi))
    if left >= 0 or right <= 0, do: throw({:trade, :no_interior_minimum})

    root =
      BracketedRoot.solve(rate, {lo, left}, {hi, right}, %{
        root_tolerance_s: 1.0e-8,
        root_max_iterations: 64
      })

    t =
      case root do
        {:ok, _, _, time, _, _, _} when time > lo and time < hi -> time
        _ -> throw({:trade, :tca_refinement_failed})
      end

    jac = stm(arc, t)
    base = Matrix.multiply(Enum.map(jac, &Enum.take(&1, 6)), seed)

    full =
      if noise do
        extra = Matrix.multiply(Enum.map(jac, &Enum.drop(&1, 6)), noise)
        Matrix.join(base, extra)
      else
        base
      end

    a = state(arc, t)
    b = %{state(c.other, t) | epoch: a.epoch}

    %{
      time_s: t,
      p: a,
      s: b,
      cp: Matrix.covariance(full),
      clean: Matrix.covariance(base),
      cs: Matrix.covariance(Matrix.multiply(stm(c.other, t), c.sseed)),
      miss_km: V.norm(V.subtract(a.position_km, b.position_km))
    }
  end

  def assess(e, r, opts \\ []) do
    Orbital.Conjunction.assess(e.p, {:inertial, e.cp}, e.s, {:inertial, e.cs}, r, opts) |> take()
  end
end
