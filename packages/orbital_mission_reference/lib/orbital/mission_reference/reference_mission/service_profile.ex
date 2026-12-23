defmodule Orbital.MissionReference.ReferenceMission.ServiceProfile do
  @moduledoc """
  Named illumination experiments for inline sites. Only mixes of different
  profiles require zero-based site-N identifiers.
  A mix is an ordered list of {profile_id, positive_weight} pairs.
  Resolve once for fixed sites, horizon and enclosing shell before discovery.
  """
  alias Orbital.Artifact.Encoding
  alias Orbital.MissionReference.ReferenceMission
  alias ReferenceMission.Coverage

  @budgets ~w(max_gap_s max_shortfall_s handover_overlap_s)
  @gate "maximum_target_sun_elevation_deg"

  def load! do
    Application.app_dir(:orbital_mission_reference, "priv/service_profiles.json")
    |> ReferenceMission.load!()
    |> validate_catalog!()
  end

  def validate_catalog!(catalog) do
    fields!(catalog, ~w(version efficacy references profiles))
    refs = catalog["references"]
    e = catalog["efficacy"]
    fields!(e, ~w(default_lm_per_w band_lm_per_w basis))

    check(
      is_integer(catalog["version"]) and catalog["version"] > 0 and is_map(refs) and
        Enum.all?(refs, fn {k, v} -> text?(k) and text?(v) end)
    )

    check(
      match?([l, h] when is_number(l) and l > 0 and is_number(h) and l < h, e["band_lm_per_w"])
    )

    [low, high] = e["band_lm_per_w"]

    check(
      is_number(e["default_lm_per_w"]) and e["default_lm_per_w"] >= low and
        e["default_lm_per_w"] <= high
    )

    check(
      is_list(e["basis"]) and e["basis"] != [] and Enum.all?(e["basis"], &Map.has_key?(refs, &1))
    )

    check(is_map(catalog["profiles"]) and map_size(catalog["profiles"]) > 0)

    for {id, p} <- catalog["profiles"] do
      check(text?(id) and Regex.match?(~r/\A[a-z0-9-]+\z/, id))
      fields!(p, [@gate, "rule", "target", "basis" | @budgets])
      fields!(p["basis"], ~w(target interval gate budgets))

      check(
        Enum.all?(p["basis"], fn {_, key} -> key == "scenario" or Map.has_key?(refs, key) end)
      )

      fields!(p["target"], ~w(statistic value unit))

      check(
        match?(
          %{"statistic" => "region_mean", "unit" => u, "value" => v}
          when u in ["lx", "W/m2"] and is_number(v) and v > 0,
          p["target"]
        )
      )

      check(is_number(p[@gate]) and p[@gate] >= -18 and p[@gate] <= 0)
      check(Enum.all?(@budgets, fn key -> is_integer(p[key]) and p[key] in 0..86400 end))

      case p["rule"] do
        %{"kind" => "horizon"} = rule ->
          fields!(rule, ["kind"])

        %{"kind" => "union", "windows" => [_, _ | _] = windows} = rule ->
          fields!(rule, ~w(kind windows))
          Enum.each(windows, &solar!/1)

        rule ->
          solar!(rule)
      end
    end

    catalog
  end

  defp solar!(rule) do
    fields!(rule, ~w(kind event sun_elevation_deg offset_s duration_s))

    check(
      rule["kind"] == "solar" and rule["event"] in ["dawn", "dusk"] and
        is_number(rule["sun_elevation_deg"]) and rule["sun_elevation_deg"] >= -18 and
        rule["sun_elevation_deg"] <= 0 and
        is_number(rule["offset_s"]) and is_number(rule["duration_s"]) and rule["duration_s"] > 0
    )
  end

  defp text?(s), do: is_binary(s) and String.trim(s) != ""
  defp fields!(m, keys), do: check(is_map(m) and Enum.sort(Map.keys(m)) == Enum.sort(keys))
  defp check(false), do: raise(ArgumentError, "invalid illumination service profile data")
  defp check(true), do: :ok

  @doc "Record the selected definitions and their sources independently of fleet geometry."
  def selection!(catalog, mix, opts \\ []) do
    opts = Keyword.validate!(opts, [:luminous_efficacy, best_effort: false])
    efficacy = Keyword.get(opts, :luminous_efficacy, catalog["efficacy"]["default_lm_per_w"])

    unless is_number(efficacy) and efficacy > 0 and is_boolean(opts[:best_effort]),
      do: raise(ArgumentError, "expected positive luminous efficacy and boolean best_effort")

    unless is_list(mix) and mix != [] and
             Enum.all?(mix, &match?({id, n} when is_binary(id) and is_integer(n) and n > 0, &1)),
           do: raise(ArgumentError, "expected profile IDs with positive integer weights")

    ids = Enum.map(mix, &elem(&1, 0))
    unless Enum.uniq(ids) == ids, do: raise(ArgumentError, "duplicate service profile")
    profiles = Map.take(catalog["profiles"], ids)

    if missing = Enum.find(ids, &(not Map.has_key?(profiles, &1))),
      do: raise(ArgumentError, "unknown service profile: #{missing}")

    sources =
      Enum.flat_map(Map.values(profiles), &Map.values(&1["basis"])) ++
        catalog["efficacy"]["basis"]

    selection = %{
      "version" => catalog["version"],
      "profiles" => profiles,
      "references" => Map.take(catalog["references"], sources),
      "efficacy" => Map.put(catalog["efficacy"], "lm_per_w", efficacy),
      "assignment" => "zero-based site index modulo total weight, in mix order",
      "mix" => Enum.map(mix, fn {id, n} -> %{"id" => id, "weight" => n} end),
      "overrides" => Map.new(opts, fn {k, v} -> {Atom.to_string(k), v} end)
    }

    Map.put(selection, "sha256", Encoding.content_digest(selection))
  end

  @doc "Apply an ordered weighted mix to a mission, retaining rejected sites."
  def resolve!(mission, shell, mix, opts \\ []) do
    resolve!(mission, shell, mix, opts, &Coverage.resolve!/3)
  end

  @doc false
  def resolve!(mission, shell, mix, opts, resolver) do
    selection = selection!(load!(), mix, opts)
    lookup = lookup(selection, mission)

    requests =
      Enum.map(mission["requests"], fn q ->
        {target, dark, _} = lookup.(q["target"]["id"])

        q
        |> put_in(["parameters", @gate], dark)
        |> put_in(~w(parameters site_service target), target)
      end)

    mission =
      resolver.(%{mission | "requests" => requests}, shell, fn q ->
        elem(lookup.(q["target"]["id"]), 2)
      end)
      |> put_in(~w(demand_distribution service_profiles), selection)

    if opts[:best_effort] do
      update_in(mission, ["requests"], fn rs ->
        Enum.map(rs, fn q -> update_in(q, ~w(parameters site_service coverage), &relax/1) end)
      end)
    else
      mission
    end
  end

  defp relax(c) do
    seconds = Enum.sum_by(c["intervals"], fn [a, b] -> b - a end)
    %{c | "max_gap_s" => :null, "max_shortfall_s" => seconds}
  end

  # Convert and bind each definition once, regardless of the number of sites.
  defp lookup(selection, m) do
    {entries, total} =
      Enum.map_reduce(selection["mix"], 0, fn row, n ->
        id = row["id"]
        p = selection["profiles"][id]
        t = p["target"]

        value =
          if t["unit"] == "lx",
            do: t["value"] / selection["efficacy"]["lm_per_w"],
            else: t["value"]

        rule =
          case p["rule"] do
            %{"kind" => "horizon"} ->
              %{
                "kind" => "absolute",
                "starts_at_s" => m["epoch_s"],
                "ends_at_s" => m["epoch_s"] + m["duration_s"]
              }

            rule ->
              rule
          end

        spec = Map.merge(Map.take(p, @budgets), %{"rule" => rule, "profile_id" => id})
        boundary = n + row["weight"]
        {{boundary, {%{t | "value" => value, "unit" => "W/m2"}, p[@gate], spec}}, boundary}
      end)

    case entries do
      [{_, entry}] ->
        fn _site -> entry end

      _ ->
        fn site ->
          i = rem(index!(site), total)
          {_, entry} = Enum.find(entries, fn {limit, _} -> i < limit end)
          entry
        end
    end
  end

  defp index!("site-" <> suffix) do
    i = String.to_integer(suffix)
    check(i >= 0 and Integer.to_string(i) == suffix)
    i
  end

  defp index!(_), do: raise(ArgumentError, "expected a site-N target for profile assignment")

  # Replay the recorded subset so a later catalog revision cannot change
  # a saved study. Rebuilding the selection checks its digest and derived fields.
  defp validate_selection!(selection) do
    check(
      is_map(selection) and is_map(selection["efficacy"]) and is_map(selection["overrides"]) and
        is_list(selection["mix"])
    )

    catalog =
      selection
      |> Map.take(~w(version efficacy references profiles))
      |> update_in(["efficacy"], &Map.delete(&1, "lm_per_w"))
      |> validate_catalog!()

    mix =
      Enum.map(selection["mix"], fn row ->
        fields!(row, ~w(id weight))
        {row["id"], row["weight"]}
      end)

    overrides = selection["overrides"]
    opts = [best_effort: overrides["best_effort"]]

    opts =
      if Map.has_key?(overrides, "luminous_efficacy"),
        do: Keyword.put(opts, :luminous_efficacy, overrides["luminous_efficacy"]),
        else: opts

    check(selection === selection!(catalog, mix, opts))
  end

  @doc false
  def validate_bindings!(mission) do
    if selection = mission["demand_distribution"]["service_profiles"] do
      validate_selection!(selection)
      lookup = lookup(selection, mission)

      for q <- mission["requests"] do
        {target, dark, spec} = lookup.(q["target"]["id"])
        service = q["parameters"]["site_service"]
        c = service["coverage"]
        check(service["target"] == target and q["parameters"][@gate] == dark and is_map(c))

        expected =
          if selection["overrides"]["best_effort"],
            do: relax(Map.put(spec, "intervals", c["intervals"])),
            else: spec

        check(Map.take(c, Map.keys(expected)) == expected)
      end

      for row <- mission["demand_distribution"]["rejected"] do
        {_, _, spec} = lookup.(row["site"]["id"])
        check(Map.take(row["coverage"], Map.keys(spec)) == spec)
      end
    else
      check(
        not Enum.any?(
          mission["requests"],
          &get_in(&1, ~w(parameters site_service coverage profile_id))
        )
      )
    end

    :ok
  end
end
