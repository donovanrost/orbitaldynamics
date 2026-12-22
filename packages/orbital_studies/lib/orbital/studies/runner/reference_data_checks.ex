defmodule Orbital.Studies.Runner.ReferenceDataChecks do
  @moduledoc false
  alias Orbital.Artifact.Dataset
  alias Orbital.Astro.EarthOrientation.{Parameters, Series}
  alias Orbital.Astro.ReferenceData.{Finding, Policy}
  alias Orbital.Foundation.{Epoch, LeapSeconds}
  alias Orbital.Studies.DatasetLock

  def assess(study, source, input) do
    assess(study, source, input, DatasetLock.leaps(source))
  end

  def assess(study, source, input, leaps) do
    with {:ok, %Policy{settings: policy}} <- Policy.parse(input),
         :ok <- validate_element_epochs(study.scenarios),
         {:ok, spans} <- utc_spans(study.scenarios, source, leaps),
         {:ok, eop} <- orientation(source, spans, policy),
         {:ok, weather} <- space_weather(study, policy, leaps) do
      findings = eop ++ leap(spans, policy, leaps) ++ elements(study.scenarios, policy) ++ weather

      report = %{
        policy: policy,
        requested_tai_seconds_since_j2000: Enum.map(spans, &Tuple.to_list/1),
        findings: Enum.map(findings, &Finding.to_map/1),
        summary: %{
          relies_on_predicted:
            Enum.any?(
              findings,
              &(&1.check in [:predicted, :predicted_daily, :predicted_monthly] and
                  &1.outcome != :pass)
            ),
          leap_table_extrapolated: Enum.any?(findings, &(&1.check == :leap_table_expiry)),
          warning_count: Enum.count(findings, &(&1.outcome == :warn))
        }
      }

      if Enum.any?(findings, &(&1.outcome == :fail)),
        do: {:error, {:reference_data_check_failed, report}},
        else: {:ok, report}
    end
  end

  defp space_weather(study, policy, leaps) do
    case Keyword.get(study.propagator_opts, :atmosphere_provider) do
      {Orbital.Astro.Environment.NRLMSISE00, opts} ->
        weather = Keyword.fetch!(opts, :weather)
        config = Map.get(policy, "space_weather", %{})

        Enum.reduce_while(study.scenarios, {:ok, []}, fn scenario, {:ok, findings} ->
          epoch = scenario.initial_state.epoch

          with {:ok, a} <- Epoch.convert(epoch, :utc, LeapSeconds.options(leaps)),
               {:ok, b} <-
                 Epoch.convert(
                   Epoch.shift(epoch, scenario.duration_s),
                   :utc,
                   LeapSeconds.options(leaps)
                 ) do
            exposure =
              Orbital.Astro.ReferenceData.MsisWeather.exposure(
                weather,
                a.seconds_since_j2000,
                b.seconds_since_j2000
              )

            result =
              for {quality, seconds} <- Enum.sort(exposure) do
                outcome =
                  case quality do
                    :missing ->
                      Finding.action(Map.get(config, "missing", "fail"))

                    q when q in [:predicted_monthly, :predicted_daily, :unclassified] ->
                      Finding.action(Map.get(config, Atom.to_string(q), "warn"))

                    _ ->
                      :pass
                  end

                %Finding{
                  kind: :space_weather,
                  ref: weather.identity[:file_sha256] || "constant_indices",
                  check: quality,
                  measurement: %{
                    scenario_id: scenario.id,
                    utc_seconds_since_j2000: [a.seconds_since_j2000, b.seconds_since_j2000],
                    seconds: seconds
                  },
                  outcome: outcome
                }
              end

            {:cont, {:ok, findings ++ result}}
          else
            error -> {:halt, error}
          end
        end)

      _ ->
        {:ok, []}
    end
  end

  defp utc_spans(scenarios, source, leaps) do
    scenarios
    |> Enum.filter(
      &(is_struct(source, Series) or
          &1.initial_state.epoch.scale == :utc or
          &1.mean_elements != nil)
    )
    |> Enum.map(&{&1.initial_state.epoch, &1.duration_s})
    |> Enum.uniq()
    |> Enum.reduce_while({:ok, []}, fn {epoch, duration}, {:ok, acc} ->
      with {:ok, a} <- tai(source, epoch, leaps),
           {:ok, b} <- tai(source, Epoch.shift(epoch, duration), leaps) do
        {:cont,
         {:ok,
          [
            {min(a.seconds_since_j2000, b.seconds_since_j2000),
             max(a.seconds_since_j2000, b.seconds_since_j2000)}
            | acc
          ]}}
      else
        error -> {:halt, error}
      end
    end)
    |> merge_spans()
  end

  defp tai(%Series{} = s, epoch, _), do: Series.to_tai(s, epoch)

  defp tai(%Parameters{} = p, epoch, _),
    do: Epoch.convert(epoch, :tai, Parameters.time_options(p))

  defp tai(_, epoch, leaps),
    do: Epoch.convert(epoch, :tai, LeapSeconds.options(leaps))

  defp merge_spans({:error, _} = error), do: error

  defp merge_spans({:ok, spans}) do
    merged =
      spans
      |> Enum.sort()
      |> Enum.reduce([], fn
        {a, b}, [{first, last} | rest] when a <= last -> [{first, max(last, b)} | rest]
        span, acc -> [span | acc]
      end)

    {:ok, Enum.reverse(merged)}
  end

  defp orientation(%Series{} = s, spans, policy) do
    config = policy["earth_orientation"]
    ref = Dataset.ref(s.dataset)

    with {:ok, groups} <- Series.prediction_support(s, spans),
         {:ok, age} <- snapshot_age(s, ref, config["snapshot_age"], policy["as_of"]) do
      counts = Map.new(groups, fn {k, v} -> {k, v.count} end)
      leads = Map.new(groups, fn {k, v} -> {k, v.max_lead_days} end)
      predicted = Enum.any?(counts, fn {_, n} -> n > 0 end)

      {:ok,
       [
         %Finding{
           kind: :earth_orientation,
           ref: ref,
           check: :coverage,
           measurement: s.provenance.coverage_mjd,
           outcome: :pass
         },
         %Finding{
           kind: :earth_orientation,
           ref: ref,
           check: :predicted,
           measurement: counts,
           outcome: if(predicted, do: Finding.action(config["predicted"]), else: :pass)
         },
         limited(
           :earth_orientation,
           ref,
           :prediction_lead,
           leads,
           Enum.max(Map.values(leads)),
           config["prediction_lead"]
         )
       ] ++ age}
    end
  end

  defp orientation(_, _, _), do: {:ok, []}

  defp snapshot_age(_, _, nil, _), do: {:ok, []}

  defp snapshot_age(%{provenance: %{retrieved_on: %Date{} = retrieved}}, ref, limit, as_of) do
    days = Date.diff(Date.from_iso8601!(as_of), retrieved)

    if days < 0,
      do: {:error, :snapshot_from_future},
      else: {:ok, [limited(:earth_orientation, ref, :snapshot_age, days, days, limit)]}
  end

  defp snapshot_age(_, _, _, _), do: {:error, :missing_snapshot_retrieval_date}

  defp leap([], _, _), do: []

  defp leap(spans, policy, leaps) do
    expiry = LeapSeconds.expiry(leaps)
    boundary = expiry + LeapSeconds.tai_minus_utc(expiry, leaps)
    {_start, stop} = List.last(spans)

    if stop >= boundary do
      [
        %Finding{
          kind: :leap_seconds,
          ref: Dataset.ref(LeapSeconds.dataset(leaps)),
          check: :leap_table_expiry,
          measurement: %{expires_at_tai_s: boundary, last_requested_tai_s: stop},
          outcome: Finding.action(policy["leap_seconds"]["beyond_expiry"])
        }
      ]
    else
      []
    end
  end

  defp validate_element_epochs(scenarios) do
    case Enum.find(scenarios, fn
           %{mean_elements: nil} ->
             false

           %{
             mean_elements: %{epoch: %Epoch{scale: :utc}},
             initial_state: %{epoch: %Epoch{scale: :utc}}
           } ->
             false

           _ ->
             true
         end) do
      nil -> :ok
      scenario -> {:error, {:invalid_sgp4_element_age_epochs, scenario.id}}
    end
  end

  defp elements(scenarios, policy) do
    for %{mean_elements: e} = scenario <- scenarios, e != nil do
      origin = e.epoch.seconds_since_j2000
      a = (scenario.initial_state.epoch.seconds_since_j2000 - origin) / 86400
      b = a + scenario.duration_s / 86400

      measurement = %{
        catalog_number: e.catalog_number,
        element_epoch_utc_s: origin,
        min_days: min(a, b),
        max_days: max(a, b)
      }

      limited(
        :sgp4_elements,
        scenario.id,
        :element_age,
        measurement,
        max(abs(a), abs(b)),
        policy["sgp4_elements"]["element_age"]
      )
    end
  end

  defp limited(kind, ref, check, measurement, value, limit) do
    outcome =
      Finding.limit_outcome(value, limit)

    %Finding{
      kind: kind,
      ref: ref,
      check: check,
      measurement: measurement,
      limit: limit,
      outcome: outcome
    }
  end
end
