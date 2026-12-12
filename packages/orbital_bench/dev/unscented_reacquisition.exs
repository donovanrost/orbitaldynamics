# Run from orbital_estimation with mix run ../orbital_bench/dev/unscented_reacquisition.exs
alias Orbital.Astro.{EarthOrientation.Timeline, FrameTransform, Propagators.Numerical, Scenario}
alias Orbital.Estimation.{Filter, GNSS, Problem, Station}
alias Orbital.Foundation.{Epoch, Frame, Matrix, Spacecraft, StateVector, SurfaceSite}

defmodule Reacquisition do
  def state(template, x) do
    {r, v} = Enum.split(x, 3)
    %{template | position_km: List.to_tuple(r), velocity_km_s: List.to_tuple(v)}
  end

  def mean(xs), do: Enum.sum(xs) / length(xs)

  def sd(xs) do
    m = mean(xs)
    :math.sqrt(Enum.sum(Enum.map(xs, &((&1 - m) ** 2))) / (length(xs) - 1))
  end
end

:rand.seed(:exsss, {272, 19, 316})
gap = 86400
epoch = Epoch.new!(830_000_000.0, :utc)
frame = Frame.earth_inertial_j2000()
s0 = StateVector.new!({6800, 0, 0}, {0, :math.sqrt(398_600.4418 / 6800), 0}, epoch, frame)
s = Scenario.new!(:leo, Spacecraft.new!(:sat, 100), s0, duration_s: gap, output_step_s: gap)
forces = [{Numerical.Gravity, [degree: 0]}]

integrator =
  {Numerical.DOP853,
   [rel: 1.0e-13, max_step_s: 120, abs_position_km: 1.0e-10, abs_velocity_km_s: 1.0e-13]}

epoch1 = Epoch.shift(epoch, gap)
opts = [integrator: integrator, editing: false, frame_policy: Timeline.nominal()]

forecasts =
  for method <- [:extended, :unscented], into: %{} do
    {:ok, r} =
      Filter.run(
        s,
        forces,
        [],
        [method: method, covariance: GNSS.noise(1, 0.001), output_epochs: [epoch1]] ++ opts
      )

    {method, r}
  end

nominal = forecasts.extended.state
radial = Tuple.to_list(nominal.position_km)
unit = Enum.map(radial, &(&1 / :math.sqrt(Matrix.dot(radial, radial))))
{:ok, tr} = FrameTransform.prepare(frame, Frame.itrf(), epoch1, Timeline.nominal())
sub = Station.site_from_itrf("subpoint", FrameTransform.position(tr, nominal.position_km))
site = SurfaceSite.new!("station", sub.latitude_deg + 3, sub.longitude_deg)
# Three half-range samples with independent receiver noise on each pass.
offsets = [0, 15, 30]

models =
  for offset <- offsets do
    tag = Epoch.shift(epoch1, offset)
    obs = Station.new(:range, site, tag, [0], [[0.003 ** 2]], path: :two_way, scaling: :half)

    {:ok, m} =
      Station.prepare(obs, %{
        state: nominal,
        central_body: s.central_body,
        time_options: [],
        frame_policy: Timeline.nominal()
      })

    {obs, m}
  end

rows =
  for _ <- 1..500 do
    noise = for scale <- [1, 1, 1, 0.001, 0.001, 0.001], do: scale * :rand.normal()
    initial = Reacquisition.state(s0, Matrix.plus(Problem.state_vector(s0), noise))

    {:ok, arc} =
      Numerical.propagate_at(
        %{s | initial_state: initial, duration_s: gap + 30},
        forces,
        integrator,
        Enum.map(offsets, &(gap + &1))
      )

    observations =
      Enum.zip_with(arc.states, models, fn truth, {obs, m} ->
        {:ok, e} = Station.evaluate(m, %{truth.epoch => truth}, %{})
        %{obs | observed: [hd(e.predicted) + 0.003 * :rand.normal()]}
      end)

    truth = List.last(arc.states)

    results =
      for {method, r} <- forecasts, into: %{} do
        {:ok, updated} =
          Filter.run(
            %{s | initial_state: r.state},
            forces,
            observations,
            [method: method, covariance: r.covariance] ++ opts
          )

        error = Matrix.sub(Problem.state_vector(updated.state), Problem.state_vector(truth))
        pos = Enum.take(error, 3)
        white = Matrix.forward(updated.covariance_factor, error)
        {method, {Matrix.dot(pos, pos), Matrix.dot(white, white), updated.counts}}
      end

    {Problem.state_vector(hd(arc.states)), results}
  end

samples = Enum.map(rows, &elem(&1, 0))
truth_mean = Enum.zip_with(samples, &Reacquisition.mean/1)
centered = Enum.map(samples, &Matrix.sub(&1, truth_mean))

truth_cov =
  Matrix.multiply(Matrix.transpose(centered), centered)
  |> Enum.map(fn row -> Enum.map(row, &(&1 / (length(samples) - 1))) end)

truth_sigma = Enum.map(Matrix.diag(truth_cov), &:math.sqrt/1)
radii = Enum.map(samples, &Matrix.dot(unit, Enum.take(&1, 3)))

IO.inspect(
  {Reacquisition.mean(radii), Reacquisition.sd(radii),
   Reacquisition.sd(radii) / :math.sqrt(length(rows))},
  label: "truth radial mean km, sigma km, Monte Carlo SE km"
)

for {method, r} <- forecasts do
  mean = Matrix.dot(unit, Tuple.to_list(r.state.position_km))
  axis = unit ++ [0, 0, 0]
  sigma = :math.sqrt(Matrix.dot(axis, Matrix.mv(r.covariance, axis)))

  [sq, nees, counts] =
    Enum.map(rows, fn {_, results} -> Tuple.to_list(results[method]) end) |> Matrix.transpose()

  mean_error =
    Enum.zip_with(
      Matrix.sub(Problem.state_vector(r.state), truth_mean),
      truth_sigma,
      &(abs(&1) / &2)
    )
    |> Enum.max()

  cov_error =
    for {row, i} <- Enum.with_index(r.covariance), {v, j} <- Enum.with_index(row) do
      abs(v - Enum.at(Enum.at(truth_cov, i), j)) /
        (Enum.at(truth_sigma, i) * Enum.at(truth_sigma, j))
    end

  IO.inspect({method, mean_error, Enum.max(cov_error), Enum.frequencies(counts)},
    label: "max normalized forecast mean/covariance errors and pass counts"
  )

  IO.inspect({method, mean, sigma, :math.sqrt(Reacquisition.mean(sq)), Reacquisition.mean(nees)},
    label: "forecast radial mean and sigma km; posterior position RMS km and mean NEES"
  )
end

# Paired delta-method standard error for the difference in posterior RMS.
pairs =
  Enum.map(rows, fn {_, results} -> {elem(results.extended, 0), elem(results.unscented, 0)} end)

{e, u} = Enum.unzip(pairs)
er = :math.sqrt(Reacquisition.mean(e))
ur = :math.sqrt(Reacquisition.mean(u))
influence = Enum.map(pairs, fn {a, b} -> a / (2 * er) - b / (2 * ur) end)

IO.inspect({er - ur, Reacquisition.sd(influence) / :math.sqrt(length(rows))},
  label: "paired reduction in posterior position RMS and SE, km"
)
