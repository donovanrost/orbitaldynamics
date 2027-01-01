defmodule Orbital.Estimation.FitReplay do
  @moduledoc false
  alias Orbital.Astro.{FrameTransform, Propagators.Numerical}
  alias Orbital.Estimation.{FrozenFit, FrozenLinearization, GNSS, Problem}
  alias Orbital.Foundation.{Frame, SquareRoot, Vector3}

  @forces [{Numerical.Gravity, [degree: 2]}]
  @integrator {Numerical.DOP853, [rel: 1.0e-13, max_step_s: 30.0]}

  def cases({s, stations, policy}) do
    trial = update_in(s.initial_state.position_km, &Vector3.add(&1, {0.004, -0.006, 0.002}))
    times = for i <- 1..10, off <- [-2, 0], do: i * 20 + off
    fixes = fixes(trial, times, policy) |> Enum.take(4)
    mixed = stations |> Enum.take(18) |> List.update_at(8, &%{&1 | enabled: false})

    prior = %{
      mean: Problem.state_vector(trial.initial_state),
      covariance: GNSS.noise(0.1, 0.001, 0.25)
    }

    opts = [frame_policy: policy, integrator: @integrator, prior: prior]
    # Keep the same propagation grid as the recorded station trial.
    reports = Enum.map(times, &Orbital.Foundation.Epoch.add(s.initial_state.epoch, &1))
    inputs = fixes(s, Enum.to_list(8..192//8), policy)

    [
      {:mixed, trial, mixed ++ fixes, [output_epochs: reports] ++ opts},
      {:terminal, trial, inputs, [output_epochs: Enum.map(inputs, & &1.epoch)] ++ opts}
    ]
  end

  defp fixes(s, times, policy) do
    {:ok, arc} = Numerical.propagate_variational_at(s, @forces, @integrator, times)

    for st <- arc.trajectory.states do
      {:ok, tr} = FrameTransform.prepare(st.frame, Frame.itrf(), st.epoch, policy)
      {r, v} = FrameTransform.Prepared.apply(tr, st.position_km, st.velocity_km_s)
      GNSS.pv(st.epoch, Frame.itrf(), r, v, GNSS.noise(0.003, 1.5e-5, 0.35))
    end
  end

  def capture({name, s, inputs, opts}) do
    {:ok, p} = Problem.prepare(s, @forces, inputs, opts)
    {:ok, result} = FrozenFit.estimate(s, @forces, inputs, opts)
    {:ok, actual} = Orbital.Estimation.estimate(s, @forces, inputs, opts)

    true =
      :erlang.term_to_binary(result, [:deterministic]) ==
        :erlang.term_to_binary(actual, [:deterministic])

    {x, updates} =
      if name == :terminal,
        do: {Problem.state_vector(result.state), result.updates},
        else: {p.x, 0}

    {:ok, fit} = FrozenLinearization.run(p, x, updates)
    {:ok, step, norm, _} = SquareRoot.solution(fit.factor)
    epochs = Enum.map(p.offsets, &Map.fetch!(p.by_offset, &1))

    rows =
      Enum.zip_with(p.obs, fit.records, fn o, rec ->
        m = o.measurement

        if m.enabled do
          raw = if name == :terminal, do: [m.raw_transform, m.raw_lower], else: []
          indices = Enum.map(m.epochs, fn t -> Enum.find_index(epochs, &(&1 == t)) end)

          row(
            [rec.status, length(m.observed), hd(indices), List.last(indices)],
            [o.lower, raw, rec.raw, rec.whitened, rec.mahalanobis_squared]
          )
        else
          "disabled"
        end
      end)

    prev =
      if updates > 0 do
        entry = Enum.at(result.history, -2)
        [row(["previous"], [entry.cost, entry.normalized_correction])]
      else
        []
      end

    finish =
      if name == :terminal do
        [
          row([result.termination], [
            result.covariance,
            result.correlation,
            Map.fetch!(result.mapped_covariances, List.last(epochs))
          ])
        ]
      else
        ["continue"]
      end

    states =
      for {epoch, index} <- Enum.with_index(epochs), name == :terminal or index < 4 do
        observation =
          if name == :terminal, do: Enum.at(p.obs, index).measurement.observed, else: []

        row(["sample", index], [
          Problem.state_vector(fit.reporting_states[epoch]),
          fit.matrices[epoch],
          observation
        ])
      end

    [
      row([name, updates], [
        x,
        p.scales,
        p.prior.mean,
        p.prior.lower,
        p.prior.rows,
        Enum.map([1, 2, 6], &p.thresholds[&1]),
        p.tolerance
      ])
    ] ++
      prev ++
      states ++
      rows ++
      [row(["solution"], [step, norm, fit.cost, fit.summary.prior_cost, fit.summary.wrms])] ++
      finish
  end

  defp row(tags, values) do
    Enum.join(tags ++ Enum.map(List.flatten(values), &Base.encode16(<<&1::float-64>>)), " ")
  end
end
