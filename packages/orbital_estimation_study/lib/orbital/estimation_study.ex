defmodule Orbital.EstimationStudy do
  @moduledoc "Runs pinned GNSS and TDM measurement files through batch estimation or sequential filtering."
  @behaviour Orbital.Studies.Manifest.Kind
  alias Orbital.EstimationStudy.Inputs
  alias Orbital.Estimation.{Evidence, Filter}
  alias Orbital.Estimation.Evidence.Product
  alias Orbital.Astro.{Propagators.Numerical.Gravity, Scenario}
  alias Orbital.Foundation.{Spacecraft, StateVector}
  alias Orbital.Artifact.Encoding

  @impl true
  def kind, do: "orbit_determination"

  @impl true
  def run(source, base, opts) do
    with true <-
           Keyword.take(opts, [:resume, :checkpoint, :resume_checkpoint, :retry_failed_from]) ==
             [],
         {:ok, rows, pins} <-
           Inputs.load(source["measurements"], base, Keyword.get(opts, :tracking_files, %{})),
         {:ok, s} <- scenario(source),
         {:ok, forces} <- forces(source["force_profile"]),
         {:ok, policy, eop_pins} <- orientation(source["earth_orientation"], s, rows, base),
         {:ok, config} <- options(source),
         config = Keyword.put(config, :frame_policy, policy),
         {:ok, result} <- fit(source["method"], s, forces, rows, config),
         pins = [%{"kind" => "manifest", "sha256" => opts[:manifest_sha256]} | eop_pins ++ pins],
         {:ok, bundle} <-
           Evidence.build(result, inputs: pins, history: Map.get(source, "history", false)),
         {:ok, summary} <- publish(bundle, source, opts) do
      {:ok, summary}
    else
      false -> {:error, :unsupported_od_run_options}
      error -> error
    end
  rescue
    e in [ArgumentError, KeyError, FunctionClauseError] ->
      {:error, {:invalid_od_manifest, Exception.message(e)}}
  end

  defp scenario(%{"state" => state, "duration_s" => duration, "object_name" => name}) do
    with {:ok, epoch} <- Inputs.epoch(state["epoch"]),
         {:ok, frame} <- Inputs.frame(state["frame"]),
         [x, y, z, vx, vy, vz] <- state["value"] do
      st = StateVector.new!({x, y, z}, {vx, vy, vz}, epoch, frame)

      {:ok,
       Scenario.new!(name, Spacecraft.new!(name, 1), st,
         duration_s: duration,
         output_step_s: max(duration, 1)
       )}
    else
      {:error, _} = e -> e
      _ -> {:error, :invalid_state}
    end
  end

  defp scenario(_), do: {:error, :invalid_scenario}
  defp forces("two_body"), do: {:ok, [{Gravity, [degree: 0]}]}
  defp forces("j2"), do: {:ok, [{Gravity, [degree: 2]}]}
  defp forces(_), do: {:error, :unsupported_force_profile}

  defp orientation(nil, _s, rows, _base) do
    required =
      Enum.any?(rows, fn
        %Orbital.Estimation.Station{} -> true
        %Orbital.Estimation.GNSS{frame: %{name: :itrf}} -> true
        _ -> false
      end)

    if required, do: {:error, :earth_orientation_required}, else: {:ok, :frame_bias, []}
  end

  defp orientation("nominal_zero", _, _, _),
    do: {:ok, Orbital.Astro.EarthOrientation.Timeline.nominal(), []}

  defp orientation(input, s, _, base) do
    first = s.initial_state.epoch
    last = Orbital.Foundation.Epoch.add(first, s.duration_s)

    with {:ok, [earth_orientation: series]} <-
           Orbital.Studies.Manifest.EarthOrientationInput.parse(input, base),
         {:ok, timeline} <- Orbital.Astro.EarthOrientation.Timeline.prepare(series, first, last) do
      {:ok, timeline,
       [Map.take(input, ~w(path sha256 format)) |> Map.put("kind", "earth_orientation")]}
    end
  end

  defp options(source) do
    raw = Map.get(source, "estimator", %{})

    keys = [
      :editing,
      :max_iterations,
      :tolerance,
      :warmup,
      :divergence_limit,
      :covariance,
      :noise_step_s
    ]

    with true <-
           is_map(raw) and
             Map.keys(raw) --
               (Enum.map(keys, &to_string/1) ++
                  ~w(prior thresholds process_noise filter sigma_points)) ==
               [],
         {:ok, filter_opts} <- filter_options(raw),
         {:ok, epochs} <-
           Inputs.traverse(Map.get(source, "reporting_epochs", []), &Inputs.epoch/1) do
      opts = for key <- keys, Map.has_key?(raw, to_string(key)), do: {key, raw[to_string(key)]}

      opts =
        if pr = raw["prior"],
          do:
            Keyword.put(opts, :prior, %{
              mean: Map.fetch!(pr, "mean"),
              covariance: Map.fetch!(pr, "covariance")
            }),
          else: opts

      opts =
        if ts = raw["thresholds"],
          do:
            Keyword.put(
              opts,
              :thresholds,
              Map.new(ts, fn {k, v} -> {String.to_integer(k), v} end)
            ),
          else: opts

      opts =
        if q = raw["process_noise"],
          do:
            Keyword.put(
              opts,
              :process_noise,
              {:snc,
               [
                 frame: %{"ric" => :ric, "inertial" => :inertial}[q["frame"]],
                 psd: List.to_tuple(q["psd"])
               ]}
            ),
          else: opts

      {:ok, Keyword.put(opts ++ filter_opts, :output_epochs, epochs)}
    else
      false -> {:error, :unknown_estimator_option}
      e -> e
    end
  end

  defp filter_options(raw) do
    kinds = %{"extended" => :extended, "unscented" => :unscented}
    sigma = Map.get(raw, "sigma_points", %{})

    with true <- is_map(sigma) and Map.keys(sigma) -- ~w(alpha beta kappa) == [],
         true <- not Map.has_key?(raw, "filter") or Map.has_key?(kinds, raw["filter"]) do
      opts = if Map.has_key?(raw, "filter"), do: [method: kinds[raw["filter"]]], else: []

      if Map.has_key?(raw, "sigma_points") do
        values =
          for key <- [:alpha, :beta, :kappa],
              Map.has_key?(sigma, to_string(key)),
              do: {key, sigma[to_string(key)]}

        {:ok, Keyword.put(opts, :sigma_points, values)}
      else
        {:ok, opts}
      end
    else
      _ -> {:error, :invalid_filter_options}
    end
  end

  defp fit("batch", s, f, z, o), do: Orbital.Estimation.estimate(s, f, z, o)

  defp fit(method, s, f, z, o) when method in ~w(filter filter_smoothed),
    do: Filter.run(s, f, z, Keyword.put(o, :smoother, method == "filter_smoothed"))

  defp fit(_, _, _, _, _), do: {:error, :unknown_estimator}

  defp publish(bundle, source, opts) do
    path = Keyword.get(opts, :output, "od_solution.json")
    dir = Path.dirname(path)

    meta = %{
      object_name: Map.fetch!(source, "object_name"),
      object_id: Map.fetch!(source, "object_id"),
      originator: Map.fetch!(source, "originator"),
      creation_date: opts[:generated_at] || Map.fetch!(source, "creation_date")
    }

    with {:ok, kvn} <- Product.opm(bundle.solution, meta, :kvn),
         {:ok, xml} <- Product.opm(bundle.solution, meta, :xml) do
      digest = Encoding.content_digest(bundle.solution)

      artifacts =
        for key <- [:residuals, :history],
            value = bundle[key],
            do:
              {Path.join(dir, bundle.solution["references"][to_string(key)] <> ".json"),
               Evidence.encode(value)}

      outputs =
        artifacts ++
          [
            {Path.join(dir, digest <> ".opm"), kvn},
            {Path.join(dir, digest <> ".xml"), xml},
            {Path.join(dir, digest <> ".md"), Product.markdown(bundle)},
            {path, Evidence.encode(bundle.solution)}
          ]

      with :ok <- write_files(outputs),
           do:
             {:ok,
              %{
                "kind" => kind(),
                "output" => path,
                "solution_digest" => digest,
                "outputs" => Enum.map(outputs, &elem(&1, 0))
              }}
    end
  end

  defp write_files(files) do
    Enum.reduce_while(files, :ok, fn {path, bytes}, _ ->
      case Orbital.Artifact.SafeOutput.write(path, bytes) do
        {:ok, ^path} -> {:cont, :ok}
        {:error, _} = e -> {:halt, e}
      end
    end)
  end

  @doc "Loads the content-pinned OD state into a propagation study and records its upstream identity."
  def seed(study, path, digest, opts \\ []) do
    with {:ok, bytes} <- File.read(path),
         {:ok, %{"schema_contract" => "od_solution.v1"} = s} <- Evidence.decode(bytes),
         true <- Encoding.content_digest(s) == digest,
         {:ok, epoch} <- Inputs.epoch(s["epoch"]),
         {:ok, frame} <- Inputs.frame(s["frame"]["name"]),
         [x, y, z, vx, vy, vz] <- s["state"],
         [scenario] <- study.scenarios,
         true <- frame.center == scenario.central_body.name do
      st = StateVector.new!({x, y, z}, {vx, vy, vz}, epoch, frame)

      craft =
        if study.propagator in [
             Orbital.Astro.Propagators.TwoBodyDrag,
             Orbital.Astro.Propagators.J2Drag
           ] do
          Enum.reduce(s["parameters"], scenario.spacecraft, fn
            %{"id" => ["force", _, "drag_coefficient"], "value" => v}, c ->
              %{c | drag_coefficient: v}

            _, c ->
              c
          end)
        else
          scenario.spacecraft
        end

      seeded = %{
        study
        | scenarios: [%{scenario | initial_state: st, spacecraft: craft}],
          metadata: Map.put(study.metadata, :od_solution_sha256, digest)
      }

      case Keyword.fetch(opts, :covariance) do
        :error ->
          {:ok, seeded}

        {:ok, config} when is_list(config) ->
          with {:ok, cov} <- Product.covariance_seed(s, st),
               true <- Keyword.keyword?(config) and is_list(config[:forces]) do
            craft =
              Enum.reduce(s["parameters"], craft, fn
                %{"id" => ["force", _, "drag_coefficient"], "value" => v}, c ->
                  %{c | drag_coefficient: v}

                %{"id" => ["force", _, "solar_radiation_pressure_coefficient"], "value" => v},
                c ->
                  %{c | solar_radiation_pressure_coefficient: v}

                _, c ->
                  c
              end)

            {:ok,
             %{
               seeded
               | scenarios: [%{scenario | initial_state: st, spacecraft: craft}],
                 propagator: Orbital.Astro.Propagators.Numerical.Covariance,
                 propagator_opts: Keyword.put(config, :seed, cov)
             }}
          else
            false -> {:error, :missing_covariance_forces}
            e -> e
          end

        _ ->
          {:error, :invalid_covariance_configuration}
      end
    else
      false -> {:error, :od_seed_identity_or_frame}
      {:error, _} = e -> e
      _ -> {:error, :invalid_seed}
    end
  end
end
