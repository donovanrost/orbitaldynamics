defmodule Orbital.MissionVerification.PlanValidation.Thermal do
  @moduledoc "Independent analytic temperature accounting when phase heat is constant across all motion kinds. No resource or motion helpers."
  alias Orbital.MissionVerification.PlanValidation.Checker, as: C

  @phases ~w(activity brake hold continuation slew_accelerate slew_cruise slew_decelerate settle ramp_to_tracking)

  def check(inputs, report, label) do
    Enum.reduce(get_in(inputs, ["study", "resources", "assets"]) || %{}, {[], %{}}, fn {asset,
                                                                                        models},
                                                                                       acc ->
      Enum.reduce(
        Enum.filter(models, &(&1["model"] in ["thermal", "thermal_network"])),
        acc,
        fn model, {issues, expected} ->
          {more, prediction} =
            model(inputs, report, asset, model, label <> "/" <> asset <> "/" <> model["id"])

          expected =
            if prediction,
              do:
                Map.update(
                  expected,
                  asset,
                  %{model["id"] => prediction},
                  &Map.put(&1, model["id"], prediction)
                ),
              else: expected

          {issues ++ more, expected}
        end
      )
    end)
  end

  defp model(i, r, asset, %{"model" => "thermal_network"} = m, path),
    do: Orbital.MissionVerification.PlanValidation.Network.verify(i, r, asset, m, path)

  defp model(i, r, asset, m, path) do
    try do
      c = m["configuration"]

      numeric =
        Enum.all?(
          ~w(initial_temperature_k heat_capacity_j_k sink_temperature_k conductance_w_k minimum_temperature_k maximum_temperature_k),
          &is_number(c[&1])
        )

      unless numeric, do: throw({:unsupported, "thermal parameters are not completely declared"})

      unless c["heat_capacity_j_k"] > 0 and c["conductance_w_k"] >= 0 and
               c["minimum_temperature_k"] > 0 and
               c["maximum_temperature_k"] >= c["minimum_temperature_k"] and
               c["sink_temperature_k"] > 0 and c["initial_temperature_k"] > 0,
             do: raise(ArgumentError, "invalid thermal configuration")

      phase = Enum.map(@phases, &c["phase_heat_w"][&1]) |> Enum.uniq()

      unless c["solar_absorption"] ||
               (length(phase) == 1 and is_number(hd(phase)) and hd(phase) >= 0),
             do:
               throw(
                 {:unsupported,
                  "independent thermal accounting requires complete equal phase heat"}
               )

      heat = hd(phase)
      h = i["study"]["horizon"]
      policy = get_in(i, ["study", "path_constraints", "assets", asset])
      timeline = Orbital.MissionVerification.PlanValidation.ResourceTimeline.segments(i, r, asset)

      if c["solar_absorption"] do
        panels =
          for row <- i["study"]["resources"]["assets"][asset],
              row["model"] == "battery",
              panel <- get_in(row, ["configuration", "generation", "panels"]) || [],
              panel["drive"],
              do: panel

        solar_levels(
          r,
          asset,
          m,
          path,
          put_in(c, ["solar_absorption", "panels"], panels),
          timeline,
          policy
        )
      else
        times = [h["starts_at_s"] | Enum.map(timeline, & &1.b)]

        {segments, last} =
          Enum.map_reduce(timeline, c["initial_temperature_k"], fn %{a: a, b: b, mode: mode}, t ->
            params = policy["modes"][mode]
            q = params["thermal_heat_w"]
            extra = params["thermal_rejection_w_k"]

            unless is_number(q) and q >= 0 and is_number(extra) and extra >= 0,
              do: throw({:unsupported, "thermal mode inputs missing"})

            segment = %{a: a, b: b, t: t, q: q + heat, k: c["conductance_w_k"] + extra}
            {segment, evolve(segment, b - a, c)}
          end)

        at = fn t ->
          s = Enum.find(segments, &(&1.a <= t and t < &1.b)) || List.last(segments)
          evolve(s, t - s.a, c)
        end

        values = Enum.map(times, at)
        low = Enum.min(values)
        high = Enum.max(values)

        issues =
          C.check(
            low >= c["minimum_temperature_k"] - 1.0e-9,
            "thermal_cold_limit",
            path,
            "analytic history crosses cold limit"
          ) ++
            C.check(
              high <= c["maximum_temperature_k"] + 1.0e-9,
              "thermal_hot_limit",
              path,
              "analytic history crosses hot limit"
            )

        found =
          Enum.filter(
            get_in(r, ["attitude_planning", "resource_feasibility", "assets", asset, "models"]) ||
              [],
            &(&1["id"] == m["id"])
          )

        unless length(found) == 1, do: raise(ArgumentError, "one thermal evidence model required")
        levels = hd(found)["levels"]

        unless is_list(levels) and length(levels) in 1..6,
          do: raise(ArgumentError, "thermal levels missing")

        issues =
          issues ++
            Enum.flat_map(levels, fn level ->
              samples = level["samples"]
              epochs = Enum.map(samples, & &1["epoch_s"])

              C.check(
                hd(epochs) == hd(times) and List.last(epochs) == List.last(times) and
                  level["evaluated_through_s"] == List.last(times) and
                  Enum.all?(times, fn t -> Enum.any?(epochs, &(&1 == t)) end) and
                  is_number(level["sample_step_s"]) and
                  level["sample_step_s"] > 0 and
                  Enum.all?(Enum.chunk_every(epochs, 2, 1, :discard), fn [a, b] ->
                    b > a and b - a <= level["sample_step_s"] + 1.0e-7
                  end),
                "thermal_coverage",
                path,
                "temperature samples do not cover horizon and mode boundaries"
              ) ++
                C.check(
                  C.near?(level["initial_state"]["temperature_k"], c["initial_temperature_k"]) and
                    C.near?(level["final_state"]["temperature_k"], last),
                  "thermal_boundary_state",
                  path,
                  "saved thermal endpoint differs from analytic history"
                ) ++
                C.check(
                  C.near?(get_in(level, ["state_extrema", "temperature_k", "min"]), low) and
                    C.near?(get_in(level, ["state_extrema", "temperature_k", "max"]), high),
                  "thermal_extrema",
                  path,
                  "saved thermal extrema differ"
                ) ++
                C.check(
                  C.near?(
                    get_in(level, ["minimum_margins", "thermal_hot_limit", "margin"]),
                    c["maximum_temperature_k"] - high
                  ) and
                    C.near?(
                      get_in(level, ["minimum_margins", "thermal_cold_limit", "margin"]),
                      low - c["minimum_temperature_k"]
                    ),
                  "thermal_margins",
                  path,
                  "saved thermal margins differ"
                ) ++
                Enum.flat_map(samples, fn sample ->
                  t = sample["epoch_s"]

                  unless is_number(t) and t >= hd(times) and t <= List.last(times),
                    do: raise(ArgumentError, "thermal sample outside horizon")

                  C.check(
                    C.near?(sample["state"]["temperature_k"], at.(t)),
                    "thermal_sample_state",
                    path,
                    "saved temperature differs from independent analytic history"
                  )
                end)
            end)

        {issues,
         %{
           "temperature_k" => last,
           "minimum_temperature_k" => low,
           "maximum_temperature_k" => high
         }}
      end
    rescue
      e in [
        MatchError,
        ArgumentError,
        KeyError,
        BadMapError,
        FunctionClauseError,
        ArithmeticError,
        Protocol.UndefinedError
      ] ->
        {[C.issue("thermal_schema", path, Exception.message(e))], nil}
    catch
      {:unsupported, message} ->
        {[C.issue("thermal_model_unsupported", path, message, "unsupported")], nil}
    end
  end

  alias Orbital.Foundation.{Arguments, Quaternion}
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.MissionVerification.PlanValidation.ResourceTimeline

  defp solar_levels(r, asset, m, path, c, timeline, policy) do
    models = get_in(r, ["attitude_planning", "resource_feasibility", "assets", asset, "models"])
    [model] = Enum.filter(models, &(&1["id"] == m["id"]))

    results =
      Enum.map(model["levels"], fn level ->
        [first | samples] = level["samples"]
        initial = c["initial_temperature_k"]

        unless first["epoch_s"] == hd(timeline).a and
                 C.near?(first["state"]["temperature_k"], initial),
               do: raise(ArgumentError, "thermal initial sample")

        {last, stop, low, high} =
          Enum.reduce(samples, {initial, first["epoch_s"], initial, initial}, fn row,
                                                                                 {t, a, lo, hi} ->
            b = row["epoch_s"]
            mid = a + (b - a) / 2
            seg = Enum.find(timeline, &(&1.a <= a and b <= &1.b))

            unless is_map(seg) and b > a and row["starts_at_s"] == a and row["ends_at_s"] == b and
                     row["evaluated_at_s"] == mid and b - a <= level["sample_step_s"] + 1.0e-7,
                   do: raise(ArgumentError, "thermal sample grid")

            metrics = row["metrics"]
            pose = ResourceTimeline.pose(seg, mid)
            q = Quaternion.new!(metrics["quaternion_wxyz"])

            if pose && Quaternion.distance_deg(q, pose["quaternion_wxyz"]) > 1.0e-7,
              do: raise(ArgumentError, "thermal attitude")

            watts = solar_power(c["solar_absorption"], metrics, q)
            params = policy["modes"][seg.mode]
            heat = c["phase_heat_w"][seg.phase]

            unless Enum.all?(
                     [heat, params["thermal_heat_w"], params["thermal_rejection_w_k"]],
                     &(is_number(&1) and &1 >= 0)
                   ),
                   do: throw({:unsupported, "thermal mode or phase inputs missing"})

            input = heat + params["thermal_heat_w"] + watts
            k = c["conductance_w_k"] + params["thermal_rejection_w_k"]
            next = evolve(%{t: t, q: input, k: k}, b - a, c)

            unless C.near?(metrics["absorbed_solar_w"], watts) and
                     C.near?(metrics["heat_input_w"], input) and
                     C.near?(row["state"]["temperature_k"], next),
                   do: raise(ArgumentError, "thermal solar sample")

            {next, b, min(lo, next), max(hi, next)}
          end)

        valid =
          stop == List.last(timeline).b and low >= c["minimum_temperature_k"] - 1.0e-9 and
            high <= c["maximum_temperature_k"] + 1.0e-9 and
            C.near?(level["final_state"]["temperature_k"], last) and
            C.near?(level["state_extrema"]["temperature_k"]["min"], low) and
            C.near?(level["state_extrema"]["temperature_k"]["max"], high)

        {C.check(valid, "thermal_solar_history", path, "solar heat history or limits disagree"),
         %{
           "temperature_k" => last,
           "minimum_temperature_k" => low,
           "maximum_temperature_k" => high
         }}
      end)

    if results == [], do: raise(ArgumentError, "missing thermal levels")
    {Enum.flat_map(results, &elem(&1, 0)), elem(List.last(results), 1)}
  end

  def solar_power(solar, m, q) do
    u = Arguments.unit!(m["sun_inertial"], "Sun")
    r = List.to_tuple(m["position_km"])
    d = V.dot(r, u)
    radius = m["radius_km"]
    unless is_number(radius) and radius > 0, do: raise(ArgumentError, "invalid thermal radius")

    fraction =
      case solar["shadow_model"] do
        "cylindrical_point_sun" ->
          if d < 0 and V.norm(V.subtract(r, V.scale(u, d))) < radius, do: 0.0, else: 1.0

        "finite_sun" ->
          a = :math.asin(solar["solar_radius_km"] / m["solar_range_km"])
          b = :math.asin(radius / V.norm(r))
          visible(a, b, :math.atan2(V.norm(V.cross(r, u)), -d))

        _ ->
          raise ArgumentError, "invalid thermal shadow model"
      end

    unless abs(fraction - m["visible_fraction"]) < 1.0e-8,
      do: raise(ArgumentError, "thermal eclipse fraction")

    fraction *
      Enum.sum_by(solar["surfaces"], fn surface ->
        normal =
          if id = surface["array"] do
            [panel] = Enum.filter(solar["panels"], &(&1["id"] == id))
            sample = m["array_samples"][id]
            n = Orbital.MissionVerification.PlanValidation.ArrayGeometry.normal(panel, sample, q)

            if V.norm(V.subtract(n, List.to_tuple(sample["normal_inertial"]))) > 1.0e-9,
              do: raise(ArgumentError, "thermal array normal")

            case surface["side"] do
              "front" -> n
              "back" -> V.scale(n, -1)
            end
          else
            Quaternion.rotate(q, Arguments.unit!(surface["normal_body"], "normal"))
          end

        max(0, V.dot(normal, u)) * solar["irradiance_w_m2"] * surface["area_m2"] *
          surface["absorptivity"]
      end)
  end

  # Independent angular-disc area from the common chord and two sectors.
  defp visible(a, b, d) when d >= a + b, do: 1.0
  defp visible(a, b, d) when d <= b - a, do: 0.0
  defp visible(a, b, d) when d <= a - b, do: 1 - b * b / (a * a)

  defp visible(a, b, d) do
    x = (d * d + a * a - b * b) / (2 * d)
    h = :math.sqrt(max(0.0, a * a - x * x))
    overlap = a * a * :math.atan2(h, x) + b * b * :math.atan2(h, d - x) - d * h
    1 - overlap / (:math.pi() * a * a)
  end

  # Independent Duhamel-form solution. A convergent series retains tiny heat inputs.
  defp evolve(s, dt, c) do
    x = s.k * dt / c["heat_capacity_j_k"]
    decay = :math.exp(-x)

    phi =
      if x < 0.01 do
        Enum.reduce(1..12, {1.0, 1.0}, fn n, {term, sum} ->
          term = term * -x / (n + 1)
          {term, sum + term}
        end)
        |> elem(1)
      else
        (1 - decay) / x
      end

    s.t * decay + c["sink_temperature_k"] * (1 - decay) + s.q * dt / c["heat_capacity_j_k"] * phi
  end
end
