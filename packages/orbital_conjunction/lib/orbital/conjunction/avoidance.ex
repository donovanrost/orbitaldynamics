defmodule Orbital.Conjunction.Avoidance do
  @moduledoc """
  Compare single RTN impulses against a Pc or miss-distance threshold.
  Epoch offsets are seconds from the primary scenario start. Magnitudes are
  m/s. See the package README for the input map and validity limits.
  """
  alias Orbital.Artifact.Encoding

  alias Orbital.Conjunction.Avoidance.{
    Arc,
    Input,
    ReportSpec,
    Rescreen,
    Search,
    Sensitivity,
    Verify
  }

  alias Orbital.Foundation.{Epoch, Vector3}

  def run(opts) do
    c = prepare(opts)

    trials = trials(c)
    {catalog, rows} = Rescreen.apply(c, trials)

    report =
      Encoding.encode_value(%{
        schema_contract: "avoidance_trade_report.v1",
        inputs: inputs(c),
        baseline: c.baseline,
        catalog: catalog,
        frontiers: rows
      })

    report = Map.put(report, "epochs", ReportSpec.summaries(report["frontiers"]))
    {:ok, Map.put(report, "report_sha256", Encoding.content_digest(report))}
  rescue
    ArithmeticError -> {:error, :numerical_range}
  catch
    {:trade, r} -> {:error, r}
  end

  # Workers need the short secondary arc and the burn's initial factor only.
  # Keep dense primary interpolation in the caller for finite and catalog runs.
  defp trials(c) do
    jobs =
      for t <- c.burns_s, epoch = Sensitivity.epoch(c, t), dir <- c.directions, do: {epoch, dir}

    if length(jobs) >= 8 and c.catalog == nil and c.thrust_n == nil and
         not Search.pass?(c.threshold, c.baseline) and System.schedulers_online() > 1 do
      context = Map.drop(c, [:primary, :cdm, :frame_provider, :pseed])

      jobs
      |> Task.async_stream(
        fn {epoch, dir} ->
          try do
            {row, _} = Search.run(context, epoch, dir)
            {row, nil}
          rescue
            ArithmeticError -> {:error, :numerical_range}
          catch
            {:trade, r} -> {:error, r}
          end
        end,
        max_concurrency: min(4, System.schedulers_online()),
        ordered: true,
        timeout: :infinity
      )
      |> Enum.map(fn
        {:ok, {:error, r}} -> throw({:trade, r})
        {:ok, pair} -> pair
      end)
    else
      for {epoch, dir} <- jobs do
        {row, arc} = Search.run(c, epoch, dir)
        {row, Rescreen.track(c, arc)}
      end
    end
  end

  @doc false
  def prepare(opts) do
    c = normalize(opts) |> Arc.prepare()
    e = Verify.evidence(c, c.nominal)

    baseline = %{
      time_s: c.nominal.time_s,
      dv_m_s: 0,
      miss_km: c.nominal.miss_km,
      pc: e.pc,
      evidence: e
    }

    Map.merge(c, %{
      baseline: baseline,
      impact_states: Enum.map(c.impact_s, &Arc.state(c.primary, &1))
    })
  end

  defp normalize(opts) do
    Input.prepare(opts)
  rescue
    _ in [
      KeyError,
      ArgumentError,
      MatchError,
      FunctionClauseError,
      Protocol.UndefinedError,
      BadMapError
    ] ->
      throw({:trade, :invalid_input})
  end

  defp cdm_difference(%{primary_reference: reference, reconstruction: :none} = c) do
    state = Arc.state(c.primary, c.reference_s)

    %{
      position_km: Vector3.subtract(state.position_km, reference.position_km),
      velocity_km_s: Vector3.subtract(state.velocity_km_s, reference.velocity_km_s)
    }
  end

  defp cdm_difference(_), do: nil

  defp inputs(c) do
    scenario = c.scenario

    fields =
      Map.take(
        c,
        ~w(earliest_s blackouts_s window_s reference_s burns_s directions grid_m_s threshold gates isp_s thrust_n impact_s max_trials max_samples max_half_width_s reconstruction radius_km radius_source)a
      )

    fields =
      if c.pc3d,
        do:
          Map.merge(fields, %{
            pc3d: Map.new(c.pc3d),
            crossing: :nominal_2d
          }),
        else: fields

    seeds = {scenario.initial_state, c.primary_covariance, c.secondary, c.secondary_covariance}

    Map.merge(fields, %{
      origin: Epoch.to_map(scenario.initial_state.epoch),
      frame: scenario.initial_state.frame.name,
      scenario: scenario.id,
      spacecraft: scenario.spacecraft,
      duration_s: scenario.duration_s,
      scenario_minus_cdm: cdm_difference(c),
      cdm_id: if(c[:cdm], do: c.cdm.header.message_id),
      forces: c.primary.descriptions,
      cdm_deviations: if(c[:cdm], do: c.cdm.deviations, else: []),
      integrator: c.integrator,
      seed_sha256: Encoding.content_digest(Encoding.encode_value(seeds)),
      choices_sha256: Encoding.content_digest(Encoding.encode_value(fields))
    })
  end
end
