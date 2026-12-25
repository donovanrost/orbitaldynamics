defmodule Orbital.Studies.Runner.ReferenceDataChecks do
  @moduledoc false
  alias Orbital.Artifact.Dataset
  alias Orbital.Astro.EarthOrientation.{Parameters, Series}
  alias Orbital.Astro.ReferenceData.{Checks, Finding, Policy}
  alias Orbital.Foundation.{Epoch, LeapSeconds}
  alias Orbital.Studies.DatasetLock

  def assess(study, source, input) do
    assess(study, source, input, DatasetLock.leaps(source))
  end

  def assess(study, source, input, leaps) do
    with {:ok, %Policy{settings: policy}} <- Policy.parse(input),
         :ok <- validate_element_epochs(study.scenarios),
         {:ok, spans} <- utc_spans(study.scenarios, source, leaps),
         {:ok, eop} <- Checks.orientation(source, spans, policy),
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
                   Epoch.add(epoch, scenario.duration_s),
                   :utc,
                   LeapSeconds.options(leaps)
                 ) do
            exposure =
              Orbital.Astro.ReferenceData.MsisWeather.exposure(
                weather,
                Epoch.to_seconds(a),
                Epoch.to_seconds(b)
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
                    utc_seconds_since_j2000: [Epoch.to_seconds(a), Epoch.to_seconds(b)],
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
           {:ok, b} <- tai(source, Epoch.add(epoch, duration), leaps) do
        {:cont,
         {:ok,
          [
            {min(Epoch.to_seconds(a), Epoch.to_seconds(b)),
             max(Epoch.to_seconds(a), Epoch.to_seconds(b))}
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
      origin = Epoch.to_seconds(e.epoch)
      a = (Epoch.to_seconds(scenario.initial_state.epoch) - origin) / 86400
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
