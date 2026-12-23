defmodule Orbital.MissionReference.IlluminationSizing do
  @moduledoc """
  Estimate simultaneous illumination and first passing fleet prefixes.
  Each named design must use a single altitude. Sites are independent, with
  no allocation, slew or resource limits. Requires the illumination NIF.
  """
  alias Orbital.Artifact.Encoding
  alias Orbital.Astro.Constellation.ShellOrbit
  alias Orbital.Foundation.{Arguments, CentralBody, Ellipsoid}
  alias Orbital.MissionReference.ReferenceMission.{Coverage, ServiceProfile}
  alias Orbital.Reflector.Models.Illumination.Native
  alias __MODULE__.{Source, Statistics}

  @solar 0.533
  @half @solar / 2
  @factor :math.tan(@half * :math.pi() / 180)
  @defaults [
    dates: ~w(2026-03-20 2026-06-21 2026-12-21),
    profiles: ~w(pv-100-1h area-work-3fc lighting-10),
    sites: for(lat <- [-38, -20, 0, 20, 35, 50], lon <- [0, 2.37], do: [lat, lon]),
    mirrors_m: [54, 100, 200],
    step_s: 10,
    elevation_deg: 45,
    transmission: 0.64,
    incidence_deg: 89.9,
    radius_km: :spot,
    efficacy: 98,
    trace: [],
    workers: 4,
    prefixes: []
  ]

  @doc "Dawn-ascending planes with a ground-track delay and optional alternating half-slot shift."
  def terminator(id, altitude, planes, slots, spacing, opts \\ []) do
    opts = Keyword.validate!(opts, stagger: true, phase: 0.0)

    unless is_integer(planes) and planes > 0 and is_integer(slots) and slots in 1..6000 and
             is_boolean(opts[:stagger]),
           do: raise(ArgumentError, "invalid layout")

    Arguments.number!(altitude, "altitude", 150, 2000)
    Arguments.positive!(spacing, "spacing")
    {_, data} = ShellOrbit.calibrate!(altitude, :sso, 365.2422 * 86400)
    shift = if opts[:stagger], do: 180 / slots, else: 0
    delta = shift - 360 / data["period_s"] * 240 * spacing

    rows =
      for i <- 0..(planes - 1) do
        p = opts[:phase] + i * delta

        %{
          "ltan_h" => 6 + (i - (planes - 1) / 2) * spacing / 15,
          "count" => slots,
          "phase_deg" => p - 360 * :math.floor(p / 360)
        }
      end

    %{
      "id" => id,
      "type" => "planes",
      "inclination_deg" => "sso",
      "altitude_km" => altitude,
      "planes" => rows
    }
  end

  @doc """
  Sweep a list of named designs. See the illumination sizing guide for
  options, supported dates and the interpretation of censored thresholds.
  """
  def run!(designs, opts \\ []) do
    o = Keyword.validate!(opts, @defaults)
    validate!(designs, o)

    unless Native.available(),
      do: raise(ArgumentError, "load the illumination kernel before sizing")

    table = Source.table()

    inputs =
      Map.new(Keyword.drop(o, [:workers]), fn {k, v} ->
        {Atom.to_string(k), if(v == :spot, do: "0.95 zenith radius", else: v)}
      end)

    inputs =
      Map.merge(inputs, %{
        "designs" => designs,
        "design_sha256" => Encoding.content_digest(designs),
        "sun" =>
          Map.take(table, ~w(source excerpt_sha256 step_s))
          |> Map.put("sha256", Encoding.content_digest(table)),
        "orientation" => "IAU 2006/2000A nominal EOP",
        "kernel" => "illumination-8/sizing-2",
        "solar_flux_w_m2" => 1361,
        "solar_diameter_deg" => @solar,
        "reflectivity" => 0.9,
        "shell_margin_km" => 30,
        "epochs_s" => Map.new(o[:dates], &{&1, table["days"][&1]["epoch_s"]})
      })

    days = Enum.map(o[:dates], &{&1, Source.day(table, &1)})

    {results, _} =
      Enum.map_reduce(days, {%{}, %{}}, fn {date, day}, cache ->
        {rows, {cache, _}} =
          Enum.map_reduce(designs, {cache, %{}}, fn named, {cache, requests_by_alt} ->
            {fleet, cache} = Source.fleet(named["design"], day, cache)
            %{altitude: alt, arcs: arcs, members: members, count: n} = fleet

            requests =
              Map.get_lazy(requests_by_alt, alt, fn ->
                Enum.flat_map(o[:profiles], &resolve(day, alt, &1, o))
              end)

            checkpoints =
              if o[:prefixes] == [], do: Enum.map(1..20, &ceil(&1 * n / 20)), else: o[:prefixes]

            bands =
              requests
              |> Task.async_stream(&evaluate(&1, arcs, members, o),
                max_concurrency: o[:workers],
                timeout: :infinity
              )
              |> Enum.flat_map(fn {:ok, rows} -> rows end)
              |> Enum.group_by(& &1.key)
              |> Enum.sort()
              |> Enum.map(fn {{profile, lat, mirror}, sites} ->
                Statistics.band(sites, n, checkpoints)
                |> Map.merge(%{
                  "design" => named["id"],
                  "state_error_m" => fleet.errors,
                  "altitude_km" => alt,
                  "date" => date,
                  "profile" => profile,
                  "latitude_deg" => lat,
                  "mirror_m" => mirror
                })
              end)

            evidence = Map.merge(fleet.evidence, %{"design" => named["id"], "date" => date})
            {{bands, evidence}, {cache, Map.put(requests_by_alt, alt, requests)}}
          end)

        {rows, cache}
      end)

    {bands, expansions} = results |> Enum.concat() |> Enum.unzip()
    points = bands |> Enum.concat() |> Enum.sort_by(& &1["altitude_km"])

    definitions =
      for id <- o[:profiles],
          do:
            ServiceProfile.selection!(ServiceProfile.load!(), [{id, 1}],
              luminous_efficacy: o[:efficacy]
            )

    report = %{
      "schema" => "illumination_sizing.v2",
      "expansions" => expansions,
      "inputs" => Map.put(inputs, "definitions", definitions),
      "points" => points,
      "seasons" => seasons(points)
    }

    Map.put(report, "sha256", Encoding.content_digest(report))
  end

  defp seasons(points) do
    points
    |> Enum.group_by(&Map.take(&1, ~w(profile latitude_deg mirror_m altitude_km)))
    |> Enum.sort()
    |> Enum.map(fn {key, rows} ->
      designs =
        rows
        |> Enum.group_by(& &1["design"])
        |> Enum.sort()
        |> Enum.map(fn {id, ps} ->
          ns = Enum.map(ps, & &1["required_prefix"])

          %{
            "design" => id,
            "full_layout_n" => hd(ps)["full_layout_n"],
            "required_prefix" => if(:null in ns, do: :null, else: Enum.max(ns))
          }
        end)

      passing = Enum.filter(designs, &is_integer(&1["required_prefix"]))

      Map.merge(key, %{
        "designs" => designs,
        "smallest_passing_layout" => Enum.min_by(passing, & &1["full_layout_n"], fn -> :null end)
      })
    end)
  end

  defp validate!(designs, o) do
    for xs <- [designs, o[:sites], o[:dates], o[:profiles], o[:mirrors_m]] do
      unless is_list(xs) and xs != [] and Enum.uniq(xs) == xs,
        do: raise(ArgumentError, "expected distinct nonempty inputs")
    end

    for named <- designs do
      Arguments.fields!(named, ~w(id design), "named sizing design")
      Arguments.id!(named["id"])
    end

    unless length(Enum.uniq_by(designs, & &1["id"])) == length(designs) and is_integer(o[:step_s]) and
             o[:step_s] in 1..3600 and
             is_integer(o[:workers]) and o[:workers] > 0 and
             Enum.all?(o[:prefixes], &(is_integer(&1) and &1 > 0)),
           do: raise(ArgumentError, "invalid sizing controls")

    for site <- o[:sites] do
      [lat, lon] = site
      Arguments.number!(lat, "latitude", -90, 90)
      Arguments.number!(lon, "longitude", -180, 180)
    end

    Enum.each(o[:mirrors_m], &Arguments.positive!(&1, "mirror side"))
    Arguments.number!(o[:elevation_deg], "mask", 0, 89.9)
    Arguments.number!(o[:incidence_deg], "incidence", 0, 89.9)
    Arguments.number!(o[:transmission], "transmission", 0, 1)
    if o[:radius_km] != :spot, do: Arguments.positive!(o[:radius_km], "disk radius")
  end

  defp resolve(day, alt, profile, o) do
    mask = o[:elevation_deg]

    requests =
      for {[lat, lon], i} <- Enum.with_index(o[:sites]) do
        site = %{
          "id" => "site-#{i}",
          "latitude_deg" => lat,
          "longitude_deg" => lon,
          "altitude_km" => 0,
          "minimum_elevation_deg" => mask
        }

        %{
          "model" => "illumination",
          "target" => site,
          "duration_s" => 1,
          "starts_at_s" => day.epoch,
          "ends_at_s" => day.epoch + 86400,
          "parameters" => %{"minimum_elevation_deg" => mask, "site_service" => %{}}
        }
      end

    mission = %{"requests" => requests, "epoch_s" => day.epoch, "duration_s" => 86400}
    shell = CentralBody.earth().equatorial_radius_km + alt + 30
    sun = fn t -> elem(Source.frame(day, t), 0) end

    m =
      ServiceProfile.resolve!(
        mission,
        shell,
        [{profile, 1}],
        [luminous_efficacy: o[:efficacy]],
        &Coverage.resolve!(&1, &2, &3, sun)
      )

    rejected =
      for r <- m["demand_distribution"]["rejected"],
          do: %{profile: profile, site: r["site"], reason: r["reason"]}

    accepted =
      for q <- m["requests"] do
        p = q["parameters"]
        service = p["site_service"]
        c = service["coverage"]

        frames =
          for [a, b] <- c["intervals"] do
            ts = Enum.map(0..(ceil((b - a) / o[:step_s]) - 1)//1, &(a + &1 * o[:step_s])) ++ [b]
            {ts, Enum.map_join(ts, &Source.frame_row(day, &1))}
          end

        site = q["target"]

        {up, g} =
          Ellipsoid.site(
            CentralBody.surface(CentralBody.earth()),
            site["latitude_deg"],
            site["longitude_deg"],
            0
          )

        radius = if o[:radius_km] == :spot, do: 0.95 * alt * @factor, else: o[:radius_km]

        constants =
          Source.pack(
            Tuple.to_list(up) ++
              Tuple.to_list(g) ++
              [
                c["shadow_radius_km"],
                @factor,
                1361,
                1,
                0.9,
                o[:transmission],
                mask,
                @half,
                0,
                o[:incidence_deg],
                p["maximum_target_sun_elevation_deg"],
                radius,
                service["target"]["value"]
              ]
          )

        %{
          profile: profile,
          site: site,
          frames: frames,
          constants: constants,
          truncated: c["truncated"]
        }
      end

    accepted ++ rejected
  end

  defp evaluate(r, arcs, members, o) do
    lat = r.site["latitude_deg"]
    lon = r.site["longitude_deg"]
    sizes = Enum.map(o[:mirrors_m], &(&1 * 1.0))

    parts =
      for {ts, frames} <- Map.get(r, :frames, []) do
        samples = Native.sizing(arcs, members, frames, r.constants, sizes)

        Enum.zip_with(samples, fn values ->
          Statistics.component(Enum.zip(ts, values), [lat, lon] in o[:trace])
        end)
      end

    for {mirror, i} <- Enum.with_index(o[:mirrors_m]) do
      components = Enum.map(parts, &Enum.at(&1, i))
      spans = Enum.map(components, &elem(&1, 0))
      ns = Enum.map(spans, & &1["required_prefix"])

      {status, n} =
        cond do
          ns == [] -> {"rejected", :null}
          :null in ns -> {"unreachable", :null}
          true -> {"reachable", Enum.max(ns)}
        end

      row = %{
        "longitude_deg" => lon,
        "status" => status,
        "required_prefix" => n,
        "components" => spans,
        "truncated" => Map.get(r, :truncated, []),
        "reason" => Map.get(r, :reason, :null)
      }

      %{key: {r.profile, lat, mirror}, row: row, components: components}
    end
  end
end
