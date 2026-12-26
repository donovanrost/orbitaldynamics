defmodule Orbital.Evidence.ExternalTruth.GmatMissionBaseline do
  @moduledoc "Offline GMAT comparison and attribution against the retained Orekit mission."
  import Orbital.Evidence.ExternalTruth.MissionBaseline
  alias Orbital.Artifact.Dataset.Bundle
  alias Orbital.Astro.EarthOrientation.Series
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Evidence.{Truth, TrajectoryComparison}
  alias Orbital.Evidence.ExternalTruth.{GmatGravity, ItrfMissionBaseline, StrictBundle}
  alias Orbital.Foundation.{Epoch, Frame, Vector3}

  @id "truth.gmat.mission_baseline"
  @orekit "truth.orekit.itrf_eop_mission_baseline"

  @doc "Return the v2 report and swap peaks in m and m/s, with per-epoch sidereal diagnostics."
  def verify(opts \\ []) do
    with {:ok, b} <- Bundle.load(Keyword.get(opts, :bundle_path, Truth.path(@id)), Truth.pin(@id)),
         {:ok, o} <- StrictBundle.load(ItrfMissionBaseline.bundle_path(), Truth.pin(@orekit)),
         :ok <- same_inputs(b, o),
         {:ok, c} <- StrictBundle.parse_properties_strict(b.members["case.properties"]),
         {:ok, states} <- parse(b.members["states.txt"], c),
         {:ok, series} <- orientation(o) do
      run(b, o, c, states, series)
    end
  end

  defp same_inputs(b, o) do
    if Map.take(b.members, ~w(case.properties finals2000A.all)) ==
         Map.take(o.source_bytes, ~w(case.properties finals2000A.all)),
       do: :ok,
       else: {:error, :mission_input_mismatch}
  end

  @doc false
  def parse(bytes, c) do
    lines = String.split(bytes, "\n")
    step = String.to_integer(c["sample_step_s"])
    duration = String.to_integer(c["duration_s"])
    start = initial_epoch(c["epoch_utc"]) |> Epoch.convert!(:tai)
    origin = {21545 + div(start.seconds, 86400), rem(start.seconds, 86400)}
    # GMAT's modified Julian origin is JD 2430000.0, 21545 days before J2000.
    if length(lines) == div(duration, step) + 2 and List.last(lines) == "" do
      Enum.zip(lines, 0..duration//step)
      |> Enum.reduce_while({:ok, []}, fn {line, t}, {:ok, acc} ->
        case parse_row(line, t, origin) do
          {:ok, row} -> {:cont, {:ok, [row | acc]}}
          error -> {:halt, error}
        end
      end)
      |> case do
        {:ok, rows} -> {:ok, Enum.reverse(rows)}
        error -> error
      end
    else
      {:error, :invalid_report_length}
    end
  end

  defp parse_row(line, t, {day, seconds}) do
    tokens = String.split(line)
    values = for token <- tokens, {x, ""} <- [Float.parse(token)], abs(x) < 1.0e6, do: x

    with 16 <- length(tokens),
         [mjd, x, y, z, vx, vy, vz, a, b, c, u, v, w, s, e, h] <- values,
         range when range > 0 <- Vector3.norm({s, e, h}) do
      drift = (mjd - day) * 86400 - seconds - t

      if abs(drift) <= 1.0e-6 do
        {:ok,
         %{
           inertial: to_row(t, {x, y, z}, {vx, vy, vz}),
           fixed: to_row(t, {a, b, c}, {u, v, w}),
           station: {t, range * 1000, :math.asin(h / range) * 180 / :math.pi()},
           drift: drift
         }}
      else
        {:error, {:epoch_drift, t}}
      end
    else
      _ -> {:error, {:invalid_report_row, t}}
    end
  end

  defp run(bundle, orekit, c, states, series) do
    epoch = initial_epoch(c["epoch_utc"])
    scenario = scenario(c, epoch)

    propagate = fn force ->
      Numerical.propagate(scenario, [force], {Numerical.DOP853, settings()})
    end

    with {:ok, interval} <- GmatGravity.interval(series, epoch, number(c, "duration_s")),
         {:ok, m} <- propagate.({GmatGravity, interval}),
         {:ok, j} <- propagate.({Numerical.Gravity, [degree: 2]}) do
      matched = rows(m, epoch)
      baseline = rows(j, epoch)
      inertial = Enum.map(states, & &1.inertial)
      fixed = Enum.map(states, & &1.fixed)

      fk5 = fn data ->
        transform(data, epoch, fn e ->
          {:ok, p} = GmatGravity.parameters(interval, e)
          GmatGravity.rotation(e, p)
        end)
      end

      same_state = fk5.(inertial)
      matched_fixed = fk5.(matched)
      baseline_fixed = Enum.map(baseline, &terrestrial(&1, epoch, series, false))

      oi = reference_rows(orekit.reference["samples"], "eme2000")
      ofix = reference_rows(orekit.reference["samples"], "itrf")

      run = %{
        "integrator" => "DOP853",
        "settings" => Map.new(settings(), fn {k, v} -> {Atom.to_string(k), v} end),
        "gravity" => "FK5 EarthFixed C20",
        "frame_model" => "direct nominal FK5 from MJ2000Eq numerics",
        "eop" => "linear Bulletin B, left LOD"
      }

      cross = %{
        "orekit" => Bundle.reference(orekit),
        "convention" => "MJ2000Eq and EME2000 numeric components"
      }

      cases = [
        {"propagation", "EME2000", inertial, matched, run, propagation()},
        {"frame_only", "EarthFixed", fixed, same_state,
         Map.drop(run, ~w(integrator settings gravity)),
         policy(
           0.00035,
           4.5e-5,
           "The 0.2854 mm peak projects onto Earth rotation with at most 13 nm remaining over the grid (peak equivalent offset 0.715 µs). Full rates versus spin alone give 40.55 µm/s, comparable to the historical 40.77 µm/s Orekit spin-only check."
         )},
        {"end_to_end", "EarthFixed", fixed, matched_fixed, run,
         policy(
           0.00036,
           4.6e-5,
           "Allow the observed FK5 rotation signal (0.2854 mm, up to 0.715 µs equivalent, under 13 nm transverse remainder) and 40.55 µm/s rate gap plus sub-micrometre propagation error."
         )},
        {"station", "EarthFixed", Enum.map(states, & &1.station), station(c, matched_fixed), run,
         TrajectoryComparison.policy(
           "WGS-84 line-of-sight projection of the fixed position error. Angular error scales inversely with slant range on this grid.",
           %{"range" => 0.0003, "elevation" => 2.0e-9}
         )},
        {"raw_inertial", "EME2000", inertial, oi, cross,
         policy(
           66,
           0.076,
           "The 2.4 mrad J2 pole tilt drives an orbital-frequency perturbation. Rounded two-hour regression peaks, not a matched accuracy claim."
         )},
        {"raw_fixed", "EarthFixed", fixed, ofix, cross,
         policy(
           65,
           0.074,
           "Measured two-hour J2 pole signal after rotation and spin transport, including FK5 versus CIO. Peaks need not coincide."
         )},
        {"closure_inertial", "EME2000", inertial, adjust(oi, matched, baseline),
         Map.merge(run, cross),
         policy(
           8.0e-7,
           1.0e-9,
           "Difference of two matched errors. Allow both integrators’ accumulated sub-micrometre numerical error over two hours."
         )},
        {"closure_fixed", "EarthFixed", fixed, adjust(ofix, matched_fixed, baseline_fixed),
         Map.merge(run, cross),
         policy(
           0.0009,
           4.6e-5,
           "Sum of matched FK5 and CIO frame errors including sidereal rounding, interpolation and spin conventions."
         )}
      ]

      reports =
        for {id, frame, ref, obs, identity, bounds} <- cases do
          coordinates = TrajectoryComparison.coordinates(frame, "UTC", c["epoch_utc"])
          data = fn rows -> %{coordinates: coordinates, rows: rows} end

          {:ok, result} =
            TrajectoryComparison.compare(id, data.(ref), data.(obs), identity, bounds,
              ric: frame == "EME2000",
              version: 2
            )

          result
        end

      report =
        TrajectoryComparison.bundle_report(
          bundle,
          %{"name" => "GMAT", "version" => "R2026a"},
          reports,
          2
        )

      swaps =
        swaps(matched, baseline, matched_fixed, epoch, series)
        |> Map.put(:sidereal, sidereal(fixed, same_state))

      if report["status"] == "pass", do: {:ok, report, swaps}, else: {:error, report, swaps}
    end
  end

  # Project the position residual onto the tangent of increasing sidereal
  # angle. This equivalent time is a diagnostic, never a state correction.
  defp sidereal(fixed, same_state) do
    Enum.zip_with(fixed, same_state, fn {t, [x, y, _] = r, _}, {t, p, _} ->
      tangent = {y, -x, 0}
      delta = Vector3.subtract(List.to_tuple(p), List.to_tuple(r))
      angle = Vector3.dot(delta, tangent) / (x * x + y * y)
      remainder = Vector3.subtract(delta, Vector3.scale(tangent, angle))

      %{
        elapsed_s: t,
        offset_us: angle * 1.0e6 / 7.292115e-5,
        remainder_m: Vector3.norm(remainder)
      }
    end)
  end

  defp transform(data, start, at) do
    for {t, r, v} <- data do
      {p, w} = Prepared.apply(at.(Epoch.add(start, t)), km(r), km(v))
      to_row(t, p, w)
    end
  end

  defp swaps(matched, baseline, fixed, epoch, series) do
    centered = fn src ->
      transform(matched, epoch, fn e ->
        {:ok, p} = Series.parameters(series, e, :reject)
        GmatGravity.rotation(e, p, src)
      end)
    end

    direct = centered.(Frame.gcrf())
    biased = centered.(Frame.earth_inertial_j2000())
    cio = Enum.map(matched, &terrestrial(&1, epoch, series, false))

    %{
      pole: peak(matched, baseline),
      interpolation: peak(fixed, direct),
      bias: peak(direct, biased),
      reduction: peak(biased, cio)
    }
  end

  defp peak(a, b) do
    for i <- [1, 2] do
      Enum.zip_with(a, b, fn x, y ->
        Vector3.norm(Vector3.subtract(List.to_tuple(elem(x, i)), List.to_tuple(elem(y, i))))
      end)
      |> Enum.max()
    end
  end

  # Use GMAT as the reference throughout. Subtract the predicted vector
  # difference before taking norms, preserving phase and direction.
  defp adjust(orekit, matched, baseline) do
    delta = fn o, m, b -> Enum.zip_with([o, m, b], fn [x, y, z] -> x + (y - z) end) end

    Enum.zip_with([orekit, matched, baseline], fn [{t, r, v}, {tm, p, w}, {tb, a, b}]
                                                  when t == tm and t == tb ->
      {t, delta.(r, p, a), delta.(v, w, b)}
    end)
  end

  defp policy(r, v, why),
    do: TrajectoryComparison.policy(why, %{"position_norm" => r, "velocity_norm" => v})

  defp propagation do
    %{
      "kind" => "linear_in_elapsed_time",
      "origin_s" => 0,
      "rationale" =>
        "Initial Cartesian rounding plus accumulated phase error on this two-hour grid. Halving the 10 s PD78 step moves position by 0.16 micrometres. A 0.6 micrometre final allowance implies about 0.65 nm/s at the orbital frequency.",
      "limits" => %{
        "position_norm" => %{
          "floor" => 2.0e-8,
          "rate" => 8.0e-11,
          "unit" => "m",
          "rate_unit" => "m/s"
        },
        "velocity_norm" => %{
          "floor" => 2.0e-11,
          "rate" => 9.0e-14,
          "unit" => "m/s",
          "rate_unit" => "m/s/s"
        }
      }
    }
  end
end
