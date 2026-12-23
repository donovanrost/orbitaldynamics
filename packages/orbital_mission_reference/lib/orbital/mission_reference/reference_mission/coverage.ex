defmodule Orbital.MissionReference.ReferenceMission.Coverage do
  @moduledoc """
  Resolves illumination intervals before discovery. Times are UTC seconds from J2000.
  The shell is a declared upper bound, checked at trajectory samples, not an orbit fit.
  """
  alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.{Arguments, CentralBody, Ellipsoid, Epoch, Vector3}
  @rad :math.pi() / 180

  @doc "Apply a per-request rule function to inline illumination targets, retaining rejections."
  def resolve!(mission, shell, rule_for) do
    {:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())

    sun = fn t ->
      env =
        case CachedEnvironment.at(Epoch.new!(t, :utc), dataset) do
          {:ok, env} -> env
          {:error, why} -> raise ArgumentError, "coverage Sun unavailable: #{inspect(why)}"
        end

      SphericalScene.fixed(env, Arguments.unit!(env.sun_direction, "Sun direction"))
    end

    resolve!(mission, shell, rule_for, sun)
  end

  @doc "Resolve against a supplied Earth-fixed unit Sun function for offline sizing studies."
  def resolve!(mission, shell, rule_for, sun) do
    unless is_number(mission["duration_s"]) and mission["duration_s"] >= 1 and
             mission["duration_s"] <= 86400,
           do: raise(ArgumentError, "coverage requires a positive horizon up to one day")

    start = mission["epoch_s"]
    stop = start + mission["duration_s"]

    knots =
      for i <- 0..ceil((stop - start) / 120), t = min(stop, start + i * 120), do: {t, sun.(t)}

    results =
      Enum.map(mission["requests"], fn q ->
        spec = rule_for.(q) |> Map.put_new("handover_overlap_s", 0)

        unless q["model"] == "illumination" and is_map(q["target"]) and
                 Enum.sort(Map.keys(Map.delete(spec, "profile_id"))) ==
                   ~w(handover_overlap_s max_gap_s max_shortfall_s rule) and
                 (spec["max_gap_s"] == :null or
                    (is_number(spec["max_gap_s"]) and spec["max_gap_s"] >= 0)) and
                 is_number(spec["max_shortfall_s"]) and spec["max_shortfall_s"] >= 0 and
                 is_integer(spec["handover_overlap_s"]) and spec["handover_overlap_s"] in 0..86400,
               do:
                 raise(
                   ArgumentError,
                   "expected an illumination target and coverage rule with valid gap budgets"
                 )

        resolve(q, spec, shell, knots, sun)
      end)

    accepted = for {:ok, q} <- results, do: q
    rejected = for {:reject, r} <- results, do: r

    mission
    |> Map.put("requests", accepted)
    |> Map.put("demand_distribution", %{
      "rule" => "coverage",
      "shell_radius_km" => shell,
      "rejected" => rejected
    })
  end

  @doc "Restrict study mode assignments to accepted requests after solar resolution."
  def study(study, mission) do
    ids = Enum.map(mission["requests"], & &1["id"])

    if is_map(study["path_constraints"]) do
      update_in(study, ~w(path_constraints assets), fn policies ->
        Map.new(policies, fn {id, p} ->
          {id, Map.update!(p, "activity_modes", &Map.take(&1, ids))}
        end)
      end)
    else
      study
    end
  end

  @doc "Derive shared site weights and service durations from the resolved requests."
  def shared(mission, workers, screen \\ false) do
    sites =
      Map.new(mission["requests"], fn q ->
        c = q["parameters"]["site_service"]["coverage"]

        {q["target"]["id"],
         %{
           "priority" => q["value"],
           "service" => %{
             "kind" => "coverage",
             "seconds" => Enum.sum(for [a, b] <- c["intervals"], do: b - a)
           }
         }}
      end)

    %{sites: sites, workers: workers, site_change_s: 2, coverage_screen: screen}
  end

  def validate!(%{"requests" => requests} = m) do
    active = Enum.filter(requests, &get_in(&1, ~w(parameters site_service coverage)))

    if active != [] do
      shell = m["demand_distribution"]["shell_radius_km"]

      fresh =
        resolve!(%{m | "requests" => active}, shell, fn q ->
          Map.take(
            q["parameters"]["site_service"]["coverage"],
            ~w(rule max_gap_s max_shortfall_s handover_overlap_s profile_id)
          )
        end)

      unless fresh["requests"] == active,
        do: raise(ArgumentError, "inconsistent coverage resolution")

      shell
    end
  end

  defp resolve(q, spec, shell, knots, sun) do
    p = q["parameters"]
    site = q["target"]
    body = CentralBody.earth()
    radius = body.equatorial_radius_km

    {up, ground} =
      Ellipsoid.site(
        CentralBody.surface(body),
        site["latitude_deg"],
        site["longitude_deg"],
        site["altitude_km"]
      )

    g = Vector3.norm(ground)

    unless is_number(shell) and shell > max(g, radius),
      do: raise(ArgumentError, "invalid enclosing shell")

    # The outward normal may tilt away from the geocentric vertical.
    # Enlarge both the visibility cap and the Sun depression by that tilt.
    alpha = :math.atan2(Vector3.norm(Vector3.cross(up, ground)), Vector3.dot(up, ground)) / @rad
    e = max(p["minimum_elevation_deg"], site["minimum_elevation_deg"])
    angle = (e - alpha) * @rad

    limit =
      (:math.acos(radius / shell) + :math.pi() / 2 - angle -
         :math.asin(g / shell * :math.cos(angle))) / @rad + alpha

    dark = p["maximum_target_sun_elevation_deg"]
    rule = normalize_rule(spec["rule"], dark)
    spec = Map.put(spec, "rule", rule)
    samples = Enum.map(knots, fn {t, v} -> {t, Vector3.dot(up, v), v} end)

    at = fn t ->
      v = sun.(t)
      {t, Vector3.dot(up, v), v}
    end

    a = elem(hd(samples), 0)
    b = elem(List.last(samples), 0)

    rejection = fn reason, c ->
      {:reject, %{"site" => site, "reason" => reason, "coverage" => c}}
    end

    # The darkness threshold often anchors both windows. Bisect each
    # crossing once, then reuse its bracket for clipping and anchoring.
    anchors = Map.new(thresholds(rule), fn h -> {h, crossings(samples, h, at, "anchor")} end)

    case interval(rule, anchors) do
      nil ->
        rejection.("no_solar_crossing", spec)

      {ranges, evidence} ->
        edges =
          for {h, reason} <- [{dark, "site_not_dark"}, {-limit, "reflector_shadow"}],
              h > -90,
              h < 90,
              edge <- boundaries(anchors, samples, h, at, reason),
              Enum.any?(ranges, fn [x, y] -> edge["time_s"] > x and edge["time_s"] < y end),
              do: edge

        parts =
          Enum.flat_map(ranges, fn [x, y] ->
            cuts =
              ([x, y, a, b] ++ Enum.map(edges, & &1["time_s"]))
              |> Enum.filter(&(&1 >= x and &1 <= y))
              |> Enum.sort()
              |> Enum.dedup_by(&(&1 * 1.0))

            for [l, r] <- Enum.chunk_every(cuts, 2, 1, :discard) do
              if l < a or r > b do
                {l, r, "outside_horizon"}
              else
                z = elem(at.((l + r) / 2), 1)

                cond do
                  z > :math.sin(dark * @rad) -> {l, r, "site_not_dark"}
                  limit < 90 and z < :math.sin(-limit * @rad) -> {l, r, "reflector_shadow"}
                  true -> {l, r, nil}
                end
              end
            end
          end)

        spans = for {l, r, nil} <- parts, do: [l, r]

        truncated =
          for {l, r, reason} <- parts,
              reason != nil,
              do: %{"from" => l, "to" => r, "reason" => reason}

        c =
          spec
          |> Map.merge(evidence)
          |> Map.merge(%{
            "intervals" => spans,
            "truncated" => truncated,
            "edges" => edges,
            "shell_radius_km" => shell,
            "shadow_radius_km" => radius,
            "site_radius_km" => g,
            "tilt_deg" => alpha,
            "minimum_elevation_deg" => e,
            "depression_limit_deg" => limit
          })

        if Enum.any?(spans, fn [l, r] -> r - l >= q["duration_s"] end) do
          q = %{q | "starts_at_s" => hd(hd(spans)), "ends_at_s" => List.last(List.last(spans))}
          {:ok, put_in(q, ~w(parameters site_service coverage), c)}
        else
          rejection.("insufficient_interval", c)
        end
    end
  end

  defp normalize_rule(%{"kind" => "union", "windows" => [_, _ | _] = windows} = rule, dark) do
    unless Enum.all?(windows, &match?(%{"kind" => "solar"}, &1)),
      do: raise(ArgumentError, "expected solar windows")

    %{rule | "windows" => Enum.map(windows, &normalize_rule(&1, dark))}
  end

  defp normalize_rule(%{"kind" => "solar"} = rule, dark),
    do: Map.put_new(rule, "sun_elevation_deg", dark)

  defp normalize_rule(rule, _), do: rule

  defp thresholds(%{"kind" => "union", "windows" => windows}) when length(windows) >= 2,
    do: windows |> Enum.flat_map(&thresholds/1) |> Enum.uniq()

  defp thresholds(%{
         "kind" => "solar",
         "event" => event,
         "sun_elevation_deg" => h,
         "offset_s" => o,
         "duration_s" => d
       })
       when event in ["dusk", "dawn"] and is_number(h) and h >= -18 and h <= 0 and is_number(o) and
              is_number(d) and d > 0,
       do: [h * 1.0]

  defp thresholds(%{"kind" => "absolute"}), do: []
  defp thresholds(_), do: raise(ArgumentError, "invalid coverage interval")

  defp boundaries(anchors, samples, h, at, "site_not_dark" = reason) do
    case Map.fetch(anchors, h * 1.0) do
      {:ok, edges} -> Enum.map(edges, &%{&1 | "reason" => reason})
      :error -> crossings(samples, h, at, reason)
    end
  end

  defp boundaries(_, samples, h, at, reason), do: crossings(samples, h, at, reason)

  defp interval(%{"kind" => "absolute", "starts_at_s" => x, "ends_at_s" => y}, _)
       when is_number(x) and is_number(y) and x < y,
       do: {[[x, y]], %{"anchor" => :null, "requested" => [x, y]}}

  defp interval(%{"kind" => "solar"} = rule, anchors) do
    if edge = Enum.find(anchors[rule["sun_elevation_deg"] * 1.0], &(&1["event"] == rule["event"])) do
      x = edge["time_s"] + rule["offset_s"]
      pair = [x, x + rule["duration_s"]]
      {[pair], %{"anchor" => edge, "requested" => pair}}
    end
  end

  defp interval(%{"kind" => "union", "windows" => windows}, anchors) do
    rows = for w <- windows, {_, row} <- [interval(w, anchors)], do: row

    if length(rows) == length(windows) do
      ranges =
        rows
        |> Enum.map(& &1["requested"])
        |> Enum.sort()
        |> Enum.reduce([], fn
          [a, b], [[x, y] | rest] when a <= y -> [[x, max(y, b)] | rest]
          pair, acc -> [pair | acc]
        end)
        |> Enum.reverse()

      {ranges, %{"windows" => rows, "requested" => ranges}}
    end
  end

  defp interval(_, _), do: raise(ArgumentError, "invalid coverage interval")

  defp crossings(samples, h, at, reason) do
    z = :math.sin(h * @rad)

    for [{_, u, _} = left, {_, v, _} = right] <- Enum.chunk_every(samples, 2, 1, :discard),
        below?(u, z) != below?(v, z) do
      {{a, _, s}, {b, _, t}} = bisect(left, right, z, at)
      time = if below?(u, z) != (reason == "reflector_shadow"), do: a, else: b

      %{
        "reason" => reason,
        "event" => if(u < v, do: "dawn", else: "dusk"),
        "time_s" => time,
        "bracket" => [[a, Tuple.to_list(s)], [b, Tuple.to_list(t)]]
      }
    end
  end

  defp below?(value, threshold), do: value <= threshold

  defp bisect({a, u, _} = l, {b, _, _} = r, z, at) when b - a > 0.0005 do
    mid = at.((a + b) / 2)

    if below?(u, z) == below?(elem(mid, 1), z),
      do: bisect(mid, r, z, at),
      else: bisect(l, mid, z, at)
  end

  defp bisect(l, r, _, _), do: {l, r}
end
