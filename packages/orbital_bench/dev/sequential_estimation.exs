defmodule SequentialEstimationBench do
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Estimation
  alias Orbital.Estimation.{Filter, Problem}
  alias Orbital.Foundation.Matrix
  alias Orbital.Estimation.Filter.Algebra

  @integrator {Numerical.DOP853,
               [
                 max_step_s: 30,
                 rel: 1.0e-13,
                 abs_position_km: 1.0e-10,
                 abs_velocity_km_s: 1.0e-13
               ]}
  @ids [{:force, 1, :drag_coefficient}, {:force, 3, :solar_radiation_pressure_coefficient}]
  defp options do
    sig = [10, 10, 10, 0.01, 0.01, 0.01, 0.2, 0.3]

    [
      covariance: Matrix.diagonal(Enum.map(sig, &(&1 * &1))),
      force_parameters: @ids,
      integrator: @integrator,
      editing: false,
      profile: true
    ]
  end

  def run("day") do
    s = EstimationBench.scenario(86400, 10)
    f = EstimationBench.full(s)
    z = EstimationBench.observations(s, f)
    trial = EstimationBench.trial(s, 1)
    base = filter(trial, f, z, relinearize: :every_update)
    default = filter(trial, f, z, [])

    sigmas =
      Enum.zip_with(default.nodes, base.nodes, fn a, b ->
        Enum.zip_with(
          Matrix.sub(a.filtered, b.filtered),
          Enum.map(b.covariance_factor, &Matrix.dot(&1, &1)),
          fn d, v ->
            abs(d) / :math.sqrt(v)
          end
        )
      end)

    IO.inspect(sigmas |> Matrix.transpose() |> Enum.map(&Enum.max/1),
      label: "max component error in classical posterior sigma"
    )

    filter(trial, f, z, relinearize: :never)
    filter(trial, f, z, smoother: true)

    prior = %{
      mean: Problem.state_vector(trial.initial_state) ++ [2.2, 1.2],
      covariance: options()[:covariance]
    }

    opts = Keyword.delete(options(), :covariance) ++ [prior: prior, tolerance: 0.1]
    {us, {:ok, b}} = :timer.tc(fn -> Estimation.estimate(trial, f, z, opts) end)
    IO.inspect({us, b.termination, b.updates}, label: "batch fit")
  end

  def run("unscented") do
    s = EstimationBench.scenario(86400, 10)
    f = EstimationBench.full(s)
    z = EstimationBench.observations(s, f)
    trial = EstimationBench.trial(s, 1)

    for _ <- 1..3, n <- [6, 7], method <- [:extended, :unscented] do
      covariance = options()[:covariance] |> Enum.take(n) |> Enum.map(&Enum.take(&1, n))

      opts =
        Keyword.merge(options(),
          method: method,
          covariance: covariance,
          force_parameters: Enum.take(@ids, n - 6)
        )

      {us, {:ok, r}} = :timer.tc(fn -> Filter.run(trial, f, z, opts) end)
      IO.inspect({method, n, us, r.profile}, label: "full-force day")
    end
  end

  def run("sigma_arcs") do
    s = EstimationBench.scenario(86400, 10)
    forces = EstimationBench.full(s)
    {:ok, truth} = Numerical.propagate(s, forces, @integrator)
    {module, settings} = @integrator
    integrator = {module, Keyword.put(settings, :initial_step_s, 10)}

    for mode <- [:scalar, :fleet] do
      {us, _} =
        :timer.tc(fn ->
          for st <- Enum.drop(truth.states, -1) do
            interval = %{s | initial_state: st, duration_s: 10}
            states = for i <- -6..6, do: EstimationBench.trial(interval, i / 1000).initial_state

            case mode do
              :scalar ->
                Enum.each(states, fn state ->
                  {:ok, _} =
                    Numerical.propagate_at(%{interval | initial_state: state}, forces, integrator, [
                      10
                    ])
                end)

              :fleet ->
                jobs = for i <- 0..12, do: {i, 0, 0, 2}
                config = %{scenario: interval, forces: forces, integrator: integrator}

                {:ok, results} =
                  Numerical.propagate_many(Numerical.descriptor(interval), [config], states, jobs)

                true = Enum.all?(results, &match?({:ok, _}, &1))
            end
          end
        end)

      IO.inspect({mode, us}, label: "8640 ten-second intervals, 13 state trajectories")
    end
  end

  def run("evidence") do
    alias Orbital.Estimation.Evidence
    s = EstimationBench.scenario(86400, 10)
    f = EstimationBench.full(s)
    z = EstimationBench.observations(s, f)
    trial = EstimationBench.trial(s, 1)
    prior = %{mean: Problem.state_vector(trial.initial_state) ++ [2.2,1.2], covariance: options()[:covariance]}
    batch_opts = Keyword.delete(options(),:covariance) ++ [prior: prior,tolerance: 0.1]
    dir = Path.join(System.tmp_dir!(), "od-bench-#{System.unique_integer([:positive])}")
    File.mkdir!(dir)
    try do
      for {method, fit} <- [
        batch: fn -> Estimation.estimate(trial,f,z,batch_opts) end,
        filter: fn -> Filter.run(trial,f,z,options()) end,
        smoother: fn -> Filter.run(trial,f,z,options() ++ [smoother: true]) end
      ] do
        {us,{:ok,result}} = :timer.tc(fit)
        IO.inspect({method,us},label: "solver us")
        for history <- if(method == :batch,do: [false],else: [false,true]), encoding <- [:base64,:json] do
          {build,{:ok,bundle}} = :timer.tc(fn -> Evidence.build(result,encoding: encoding,history: history) end)
          IO.inspect({method,history,encoding,build},label: "build us")
          for {key,value} <- bundle, value != nil do
            path = Path.join(dir,to_string(key))
            {write,:ok} = :timer.tc(fn -> File.write!(path,Evidence.encode(value)) end)
            {read,{:ok,_}} = :timer.tc(fn -> File.read!(path) |> Evidence.decode() end)
            IO.inspect({method,history,encoding,key,write,read,File.stat!(path).size},label: "write us, read us, bytes")
          end
        end
      end
    after
      File.rm_rf!(dir)
    end
  end

  def run("noise") do
    s = EstimationBench.scenario(3600, 10)
    f = EstimationBench.full(s)
    z = EstimationBench.observations(s, f)

    filter(EstimationBench.trial(s, 1), f, z,
      process_noise: {:snc, [frame: :ric, psd: {1.0e-13, 1.0e-12, 1.0e-13}]},
      parameter_noise: %{hd(@ids) => {:random_walk, 1.0e-9}},
      smoother: true
    )
  end

  def run("batch") do
    s = EstimationBench.scenario(3600, 10)
    f = EstimationBench.full(s)
    z = EstimationBench.observations(s, f)
    fit = fn -> EstimationBench.fit(s, f, z, @ids, 1) end
    fit.()
    times = for _ <- 1..5, do: elem(:timer.tc(fit), 0)
    IO.inspect({times, EstimationBench.median(times)}, label: "hour batch us")
  end

  def run("kernels") do
    for n <- [6, 9, 12, 15] do
      x = Matrix.zeros(n)
      h = Enum.take(Matrix.identity(n), 6)
      p = Matrix.identity(n)
      noise = Matrix.identity(6)
      lower = Matrix.pack(noise)
      update = fn -> Algebra.update(x, p, h, Enum.take(x, 6), lower, nil) end
      update.()

      med =
        for _ <- 1..7 do
          {us, _} = :timer.tc(fn -> Enum.each(1..300, fn _ -> update.() end) end)
          us / 300
        end

      IO.inspect({n, EstimationBench.median(med)}, label: "dimension, square-root update us")
    end

    s = EstimationBench.scenario(10, 10)
    f = EstimationBench.full(s)

    for {name, fun} <- [
          sigma: fn ->
            for i <- -6..6,
                do: Numerical.propagate(EstimationBench.trial(s, i / 1000), f, @integrator)
          end,
          stm: fn -> [Numerical.propagate_variational_at(s, f, @integrator, [10])] end
        ] do
      runs =
        for _ <- 1..31 do
          {us, results} = :timer.tc(fun)
          true = Enum.all?(results, &match?({:ok, _}, &1))
          us
        end

      IO.inspect({name, EstimationBench.median(runs)}, label: "full-force 10 s interval us")
    end
  end

  def run("fleet") do
    s = EstimationBench.scenario(600, 60)
    f = EstimationBench.full(s)
    z = EstimationBench.observations(s, f)

    for k <- [1, 4, 8] do
      :erlang.system_flag(:schedulers_online, k)

      run = fn ->
        Task.async_stream(
          1..64,
          fn i ->
            {:ok, r} =
              Filter.run(
                EstimationBench.trial(s, 1 + i / 1000),
                f,
                z,
                options() ++ [history: false]
              )

            r.state
          end,
          max_concurrency: k,
          ordered: true,
          timeout: :infinity
        )
        |> Enum.each(fn {:ok, _} -> :ok end)
      end

      run.()
      us = for _ <- 1..3, do: elem(:timer.tc(run), 0)
      IO.inspect({k, EstimationBench.median(us)}, label: "schedulers, fleet wall us")
    end
  end

  defp filter(s, f, z, overrides) do
    {us, {:ok, r}} = :timer.tc(fn -> Filter.run(s, f, z, Keyword.merge(options(), overrides)) end)

    IO.inspect(
      {overrides, us, :erts_debug.size_shared(r) * :erlang.system_info(:wordsize), r.profile},
      label: "options, wall us, retained bytes, stage us"
    )

    r
  end
end
