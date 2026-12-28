# Run from orbital_estimation. See docs/navigation_step.md for the frozen design.
defmodule NavigationStudy do
  alias Orbital.Astro.{Scenario, Propagators.Numerical}
  alias Orbital.Estimation
  alias Orbital.Estimation.{Filter, GNSS, Problem}
  alias Orbital.Foundation.{Epoch, Frame, Matrix, Spacecraft, StateVector}

  @forces [{Numerical.Gravity, degree: 2}]
  @noise GNSS.noise(0.005, 0.00005)
  @grid [1.0e-12, 1.0e-11, 1.0e-10, 1.0e-9, 1.0e-8]

  def run do
    truth = File.stream!("test/fixtures/full_force_pv.csv") |> Enum.map(&parse/1)
    true = length(truth) == 61

    true =
      Enum.map(truth, &Epoch.diff(&1.epoch, hd(truth).epoch)) == Enum.map(0..60, &(&1 * 60.0))

    steps = Enum.filter([5, 10, 30, 60], &integration(truth, &1))

    IO.puts(
      "q, start s, age s, [established, covered, accepted, recovered], RMS m, RMS m/s, pass"
    )

    inputs = Map.new(1..96, &{&1, fixes(truth, &1)})

    passing =
      Enum.filter(@grid, fn q ->
        for(start <- [10, 30, 50], do: score(inputs, truth, q, start, 5, 1..32)) |> Enum.all?()
      end)

    q = List.first(passing, List.last(@grid))
    held = for start <- [20, 40], gap <- [1, 5], do: score(inputs, truth, q, start, gap, 33..96)
    for gap <- [15, 30], do: score(inputs, truth, q, 10, gap, 33..96)

    IO.inspect(
      {List.last(steps), List.first(passing), steps != [] and passing != [] and Enum.all?(held)},
      label: "h, q, go"
    )

    if steps != [], do: check_ground_replay(inputs[33], q, List.last(steps))
    benchmark(inputs[33], q)
  end

  def parse(line) do
    [seconds | values] = String.split(String.trim(line), ",")
    {utc, ""} = Float.parse(seconds)
    epoch = Epoch.new!(utc, :utc) |> Epoch.convert!(:gps)
    0 = epoch.femtoseconds

    vector =
      Enum.map(values, fn v ->
        {n, ""} = Float.parse(v)
        n
      end)

    # Scenario accepts TAI for propagation. GPS and TAI have identical elapsed intervals.
    state(Epoch.convert!(epoch, :tai), vector)
  end

  defp state(epoch, [x, y, z, u, v, w]),
    do: StateVector.new!({x, y, z}, {u, v, w}, epoch, Frame.earth_inertial_j2000())

  defp scenario(st, duration),
    do:
      Scenario.new!(:navigation, Spacecraft.new!(:sat, 250), st,
        duration_s: duration,
        output_step_s: 60
      )

  defp norm(x), do: :math.sqrt(Matrix.dot(x, x))
  defp frobenius(rows), do: norm(List.flatten(rows))

  defp integration(truth, h) do
    tight =
      {Numerical.DOP853,
       [max_step_s: 5, rel: 1.0e-13, abs_position_km: 1.0e-10, abs_velocity_km_s: 1.0e-13]}

    errors =
      for i <- 10..50//10 do
        s = scenario(Enum.at(truth, i), 300)

        [a, b] =
          for method <- [{Numerical.RK4, [max_step_s: h]}, tight] do
            {:ok, arc} = Numerical.propagate_variational_at(s, @forces, method, [300])
            {Problem.state_vector(hd(arc.trajectory.states)), List.flatten(arc.stm)}
          end

        {r, v} = Matrix.sub(elem(a, 0), elem(b, 0)) |> Enum.split(3)

        [
          1000 * norm(r),
          1.0e6 * norm(v),
          Matrix.sub(elem(a, 1), elem(b, 1)) |> Enum.map(&abs/1) |> Enum.max()
        ]
      end

    [r, v, _] = maxima = Enum.zip_with(errors, &Enum.max/1)
    IO.inspect(maxima, label: "h=#{h} m, mm/s, STM")
    r <= 0.05 and v <= 0.5
  end

  def fixes(truth, i) do
    :rand.seed(:exsss, {317, 419, i})

    [prior | obs] =
      for st <- truth do
        noise = for axis <- 1..6, do: :rand.normal() * if(axis <= 3, do: 0.005, else: 0.00005)
        z = state(st.epoch, Matrix.plus(Problem.state_vector(st), noise))
        GNSS.pv(z.epoch, z.frame, z.position_km, z.velocity_km_s, @noise)
      end

    {state(prior.epoch, prior.value), obs}
  end

  def filter(initial, obs, q, n, extra) do
    options = [
      covariance: @noise,
      relinearize: :every_update,
      noise_step_s: 60,
      process_noise: {:snc, [frame: :inertial, psd: {q, q, q}]},
      output_epochs: for(i <- 1..n, do: Epoch.add(initial.epoch, 60 * i))
    ]

    {:ok, r} = Filter.run(scenario(initial, 60 * n), @forces, obs, options ++ extra)
    r
  end

  defp trial({initial, obs}, truth, q, start, gap) do
    stop = start + gap
    warm = Enum.take(obs, start)
    coast = filter(initial, warm, q, stop, [])
    recovered = filter(initial, warm ++ Enum.slice(obs, stop - 1, 4), q, stop + 3, [])
    node = List.last(coast.nodes)
    true = node.epoch == truth.epoch
    error = Matrix.sub(node.filtered, Problem.state_vector(truth))
    {r, v} = Enum.split(error, 3)
    established = List.last(coast.residuals).status == :accepted

    covered =
      Enum.zip_with(error, node.covariance_factor, fn e, row -> abs(e) <= 3 * norm(row) end)
      |> Enum.all?()

    first = Enum.at(recovered.residuals, start)
    true = first.epoch == truth.epoch
    sigma = 1000 * frobenius(Enum.take(recovered.covariance_factor, 3))

    %{
      start: established,
      covered: established and covered,
      accepted: established and first.status == :accepted,
      recovered: established and sigma <= 10,
      r: 1000 * norm(r),
      v: 1000 * norm(v),
      factors: [Enum.at(coast.nodes, start).covariance_factor, node.covariance_factor]
    }
  end

  defp score(inputs, truth, q, start, gap, seeds) do
    trials = for i <- seeds, do: trial(inputs[i], Enum.at(truth, start + gap), q, start, gap)
    n = length(trials)

    counts =
      for key <- [:start, :covered, :accepted, :recovered], do: Enum.count(trials, & &1[key])

    [r, v] = for key <- [:r, :v], do: norm(Enum.map(trials, & &1[key])) / :math.sqrt(n)
    pass = Enum.all?(counts, &(100 * &1 >= 95 * n)) and r <= 50 and v <= 0.3
    IO.inspect({q, start * 60, gap * 60, counts, r, v, pass}, charlists: :as_lists)

    if gap == 30 do
      trials
      |> Enum.map(& &1.factors)
      |> Enum.zip_with(&conditioning/1)
      |> IO.inspect(label: "factor bounds")
    end

    pass
  end

  defp conditioning(factors) do
    bounds =
      for l <- factors do
        true = Enum.all?(l, &(List.last(&1) > 0)) and Matrix.vector?(List.flatten(l), 21)
        inverse = frobenius(Matrix.whiten(l, Matrix.identity(6)))
        {1 / inverse, frobenius(l) * inverse}
      end

    {low, high} = Enum.unzip(bounds)
    {Enum.min(low), Enum.max(high)}
  end

  # Exercise the proposed ground comparator across the first held-out gap.
  defp check_ground_replay({initial, obs}, q, h) do
    fixes = Enum.take(obs, 20) ++ Enum.slice(obs, 24, 4)
    result = filter(initial, fixes, q, 28, integrator: {Numerical.RK4, max_step_s: h})
    29 = length(result.nodes)
    24 = length(result.residuals)
    margin = Enum.min_by(result.residuals, &abs(&1.mahalanobis_squared - 20.06))

    IO.inspect({result.counts, abs(margin.mahalanobis_squared / 20.06 - 1)},
      label: "ground RK4 counts and minimum relative gate margin"
    )
  end

  defp benchmark({initial, obs}, q) do
    prior = %{mean: Problem.state_vector(initial), covariance: @noise}

    batch = fn ->
      {:ok, r} = Estimation.estimate(scenario(initial, 3600), @forces, obs, prior: prior)
      r
    end

    jobs =
      for {mode, opts} <- [history: [], final: [history: false], rts: [smoother: true]],
          do: {mode, fn -> filter(initial, obs, q, 60, opts) end}

    for {mode, job} <- jobs ++ [batch: batch] do
      result = job.()

      if mode == :batch,
        do:
          IO.inspect(
            {result.termination, result.updates,
             Enum.frequencies_by(result.residuals, & &1.status)}
          )

      words = :erts_debug.size(result)
      times = for _ <- 1..9, do: elem(:timer.tc(job), 0)

      IO.inspect(
        {mode, Enum.at(Enum.sort(times), 4), words, words * :erlang.system_info(:wordsize)}
      )
    end
  end
end

if System.argv() == ["host"],
  do: Code.require_file("navigation_host.exs", __DIR__),
  else: NavigationStudy.run()
