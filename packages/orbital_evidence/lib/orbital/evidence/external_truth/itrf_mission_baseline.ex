defmodule Orbital.Evidence.ExternalTruth.ItrfMissionBaseline do
  @moduledoc "Matched J2 propagation, CIO Earth orientation and WGS-84 station checks against Orekit."
  import Orbital.Evidence.ExternalTruth.MissionBaseline
  alias Orbital.Foundation.Epoch
  alias Orbital.Astro.ReferenceData.{Checks, Finding, Policy}
  alias Orbital.Astro.Propagators.{J2, Numerical}

  alias Orbital.Evidence.TrajectoryComparison, as: Comparison
  alias Orbital.Evidence.ExternalTruth.StrictBundle

  @pin Orbital.Evidence.Truth.pin("truth.orekit.itrf_eop_mission_baseline")
  def bundle_path,
    do:
      Application.app_dir(
        :orbital_evidence,
        "priv/validation/external_truth/orekit_13_1_7_itrf_eop_mission_baseline"
      )

  @doc "Verify the pinned run. Use zero_eop: true for the orientation counterfactual."
  def verify(opts \\ []) do
    with {:ok, b} <-
           StrictBundle.load(Keyword.get(opts, :bundle_path, bundle_path()), @pin) do
      verify_loaded(b, opts)
    end
  end

  @doc false
  def comparisons do
    with {:ok, bundle} <- StrictBundle.load(bundle_path(), @pin),
         {:ok, series} <- orientation(bundle),
         {:ok, policy} <- Policy.parse(%{}),
         epoch = initial_epoch(bundle.config["epoch_utc"]),
         stop = Epoch.add(epoch, number(bundle.config, "duration_s")),
         [a, b] = Enum.map([epoch, stop], &Epoch.to_seconds(Epoch.convert!(&1, :tai))),
         {:ok, findings} <- Checks.orientation(series, [{a, b}], policy.settings) do
      checks =
        Orbital.Artifact.Encoding.stringify_keys(%{
          policy: policy.settings,
          requested_tai_seconds_since_j2000: [[a, b]],
          findings: Enum.map(findings, &Finding.to_map/1)
        })

      {:ok, adaptive(bundle), run(bundle, series, []),
       Orbital.Artifact.Dataset.ref(series.dataset), checks}
    end
  end

  defp verify_loaded(b, opts) do
    with {:ok, series} <- orientation(b) do
      run(b, series, opts)
    end
  end

  defp run(b, series, opts) do
    config = b.config
    epoch = initial_epoch(config["epoch_utc"])

    expected_offset = number(config, "tai_minus_utc_s")
    actual_offset = Epoch.to_seconds(Epoch.convert!(epoch, :tai)) - Epoch.to_seconds(epoch)
    step = Keyword.get(opts, :step_s, number(config, "integrator_step_s"))
    output = number(config, "sample_step_s")

    cond do
      expected_offset != actual_offset ->
        {:error, {:leap_offset_mismatch, expected_offset, actual_offset}}

      not is_number(step) or step <= 0 or step > output or :math.fmod(output, step) != 0 ->
        {:error, {:invalid_integrator_step, step}}

      true ->
        compare_mission(b, series, epoch, step, Keyword.get(opts, :zero_eop, false))
    end
  end

  defp compare_mission(b, series, epoch, step, zero) do
    config = b.config
    utc = config["epoch_utc"]

    run = %{
      "propagator" => "j2",
      "integrator" => "RK4",
      "step_s" => step,
      "eop" => if(zero, do: "zero", else: "finals2000A Bulletin B"),
      "frame_model" => "IAU 2006/2000A CIO",
      "case_properties_sha256" => digest(b.source_bytes["case.properties"])
    }

    orbit = config |> scenario(epoch) |> J2.propagate!(step)

    rows = b.reference["samples"]

    inertial = reference_rows(rows, "eme2000")
    fixed = reference_rows(rows, "itrf")

    obs = rows(orbit, epoch)
    apply_frame = fn states -> Enum.map(states, &terrestrial(&1, epoch, series, zero)) end
    observed_fixed = apply_frame.(obs)

    station = station(config, observed_fixed)
    station_ref = Enum.map(rows, &{&1["elapsed_s"], &1["range_m"], &1["elevation_deg"]})

    propagation =
      %{
        "kind" => "linear_in_elapsed_time",
        "origin_s" => 0,
        "rationale" =>
          "For this near-circular orbit the RK4 oscillator phase lag per step is approximately (n h)^5/120. Accumulating over t/h steps gives a position scale a (n h)^5 t/(120 h), about 0.9 micrometres per second at h=10 s; multiplying by n gives the velocity scale. A rounded engineering allowance of 5 micrometres/s and 5 nanometres/s² covers orbital coupling, with initial numerical floors of 1 micrometre and 1 nanometre/s. Against Orekit DP853 at all 25 epochs, 10 s and 5 s steps give peak errors of 15.62 and 0.94 mm, and 18.54 and 1.12 micrometres/s. Applies only to the tabulated two hours; no longer-horizon drift bound is implied.",
        "limits" => %{
          "position_norm" => %{
            "unit" => "m",
            "floor" => 1.0e-6,
            "rate" => 5.0e-6,
            "rate_unit" => "m/s"
          },
          "velocity_norm" => %{
            "unit" => "m/s",
            "floor" => 1.0e-9,
            "rate" => 5.0e-9,
            "rate_unit" => "m/s/s"
          }
        }
      }

    orientation =
      Comparison.policy(
        "Full CIO derivative with subdaily terms disabled for simple EOP. Peak differences of 0.49 mm and 0.87 micrometres/s leave margin for interpolation, spin and polar rate conventions.",
        %{
          "position_norm" => 0.002,
          "velocity_norm" => 2.0e-6
        }
      )

    combined =
      Comparison.policy(
        "Rounded envelope covering the propagation budget at 7200 s plus the independent orientation budget.",
        %{
          "position_norm" => 0.052,
          "velocity_norm" => 0.000052
        }
      )

    geometry =
      Comparison.policy("Combined position budget projected onto the station line of sight.", %{
        "range" => 0.052,
        "elevation" => 0.00001
      })

    frame_run =
      run
      |> Map.drop(~w(propagator integrator step_s))
      |> Map.put("state_source", "Orekit EME2000")
      |> Map.put("parameters", %{
        "epoch_utc" => utc,
        "count" => length(inertial),
        "step_s" => number(config, "sample_step_s"),
        "eop" => run["eop"],
        "subdaily" => [],
        "eop_sha256" => StrictBundle.digest(b, "finals2000A.all"),
        "eme2000_reference_output_sha256" => StrictBundle.digest(b, "reference-output.json")
      })

    compare = fn id, frame, reference, observed, policy, ric, identity ->
      c = Comparison.coordinates(frame, "UTC", utc)
      series = fn rows -> %{coordinates: c, rows: rows} end

      Comparison.compare(id, series.(reference), series.(observed), identity, policy,
        ric: ric,
        version: 2
      )
    end

    with {:ok, a} <-
           compare.(
             "propagation",
             "EME2000",
             inertial,
             obs,
             propagation,
             true,
             Map.drop(run, ~w(eop frame_model))
           ),
         {:ok, b1} <-
           compare.(
             "frame_only",
             "ITRF",
             fixed,
             apply_frame.(inertial),
             orientation,
             false,
             frame_run
           ),
         {:ok, c} <- compare.("end_to_end", "ITRF", fixed, observed_fixed, combined, false, run),
         {:ok, d} <-
           compare.(
             "station",
             "ITRF",
             station_ref,
             station,
             geometry,
             false,
             Map.put(run, "ellipsoid", "WGS-84")
           ) do
      report =
        Comparison.bundle_report(
          b,
          %{"name" => "Orekit", "version" => "13.1.7"},
          [a, b1, c, d],
          2
        )

      if report["status"] == "pass", do: {:ok, report}, else: {:error, report}
    end
  end

  defp adaptive(bundle) do
    config = bundle.config
    utc = config["epoch_utc"]

    epoch = initial_epoch(utc)

    settings = settings()
    coordinates = Comparison.coordinates("EME2000", "UTC", utc)

    reference = reference_rows(bundle.reference["samples"], "eme2000")

    policy =
      Comparison.policy("Matched Cartesian tolerances over the two-hour J2 arc.", %{
        "position_norm" => 0.001,
        "velocity_norm" => 1.0e-6
      })

    identity = %{
      "integrator" => "DOP853",
      "settings" => Map.new(settings, fn {k, v} -> {Atom.to_string(k), v} end)
    }

    with {:ok, trajectory} <-
           Numerical.propagate(
             scenario(config, epoch),
             [{Numerical.Gravity, [degree: 2]}],
             {Numerical.DOP853, settings}
           ),
         {:ok, comparison} <-
           Comparison.compare(
             "adaptive_j2",
             %{coordinates: coordinates, rows: reference},
             %{coordinates: coordinates, rows: rows(trajectory, epoch)},
             identity,
             policy,
             ric: true,
             version: 2
           ) do
      report =
        Comparison.bundle_report(
          bundle,
          %{"name" => "Orekit", "version" => "13.1.7"},
          [comparison],
          2
        )

      if report["status"] == "pass", do: {:ok, report}, else: {:error, report}
    end
  end

  defp digest(bytes), do: Base.encode16(:crypto.hash(:sha256, bytes), case: :lower)
end
