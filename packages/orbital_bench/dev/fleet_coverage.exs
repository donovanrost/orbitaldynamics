defmodule FleetCoverage do
  alias Orbital.MissionReference.ReferenceMission.{Coverage, ServiceProfile}

  def continuous?(opts), do: !!(opts[:coverage_target] || opts[:service_mix])

  def options!(opts) do
    cond do
      opts[:profile] && opts[:profile_mix] ->
        raise ArgumentError, "choose --profile or --profile-mix"

      opts[:profile] || opts[:profile_mix] ->
        conflicts =
          ~w(demand_seconds site_target reduced_demand coverage_target coverage_interval max_gap_s max_shortfall_s handover_overlap_s availability)a

        if Enum.any?(conflicts, &Keyword.has_key?(opts, &1)),
          do:
            raise(
              ArgumentError,
              "service profiles conflict with quotas, availability and custom coverage options"
            )

        if opts[:coverage_screen] && opts[:best_effort],
          do: raise(ArgumentError, "--best-effort conflicts with --coverage-screen")

        mix =
          if id = opts[:profile],
            do: [{id, 1}],
            else: Enum.map(String.split(opts[:profile_mix], ","), &weighted!/1)

        Keyword.put(opts, :service_mix, mix)

      opts[:luminous_efficacy] || opts[:best_effort] ->
        raise ArgumentError, "profile overrides require --profile or --profile-mix"

      true ->
        opts
    end
  end

  defp weighted!(text) do
    with [id, weight] <- String.split(text, ":"),
         {n, ""} when n > 0 <- Integer.parse(weight),
         true <- id != "" do
      {id, n}
    else
      _ ->
        raise ArgumentError,
              "expected --profile-mix id:weight,id:weight with positive integer weights"
    end
  end

  def publication_target(opts, mission) do
    cond do
      opts[:profile_mix] ->
        %{}

      opts[:profile] ->
        case mission["requests"] do
          [q | _] -> %{"site_target" => q["parameters"]["site_service"]["target"]["value"]}
          [] -> %{}
        end

      true ->
        %{"site_target" => opts[:coverage_target] || opts[:site_target] || 0.0001}
    end
  end

  # Compact drivers have no mission file alongside the result.
  def resolutions(mission) do
    Map.new(mission["requests"], fn q ->
      {q["target"]["id"], q["parameters"]["site_service"]["coverage"]}
    end)
  end

  def prepare(m, study, opts, workers) do
    unless m["duration_s"] == 86400 and !opts[:demand_seconds] and !opts[:site_target] and
             (opts[:requests_per_site] || 1) == 1,
           do:
             raise(
               ArgumentError,
               "coverage requires a fleet day and one request per site without a quota"
             )

    mission =
      if mix = opts[:service_mix] do
        ServiceProfile.resolve!(
          m,
          Keyword.get(opts, :shell_radius_km, 7100),
          mix,
          Keyword.take(opts, [:luminous_efficacy, :best_effort])
        )
      else
        custom(m, opts)
      end

    # A half-second mission trim would exclude the first grid point of
    # every request. Keep all transition, standby and acquisition constraints.
    study =
      study
      |> put_in(~w(opportunity_search entry_margin_s), 0)
      |> put_in(~w(opportunity_search exit_margin_s), 0)

    mission = put_in(mission, ~w(demand_distribution opportunity_margin_s), 0)
    study = Coverage.study(study, mission)

    {mission, study,
     Coverage.shared(mission, workers, Keyword.get(opts, :coverage_screen, false))}
  end

  defp custom(m, opts) do
    m =
      update_in(m, ["requests"], fn rs ->
        Enum.map(
          rs,
          &put_in(&1, ~w(parameters site_service target value), opts[:coverage_target])
        )
      end)

    mission =
      Coverage.resolve!(m, Keyword.get(opts, :shell_radius_km, 7100), fn q ->
        "site-" <> index = q["target"]["id"]

        rule =
          case opts[:coverage_interval] do
            nil ->
              if rem(String.to_integer(index), 2) == 0, do: "dusk:0:3600", else: "dawn:-3600:3600"

            text ->
              text
          end

        [event, offset, duration] = String.split(rule, ":")

        %{
          "rule" => %{
            "kind" => "solar",
            "event" => event,
            "offset_s" => String.to_integer(offset),
            "duration_s" => String.to_integer(duration)
          },
          "max_gap_s" => opts[:max_gap_s] || :null,
          "max_shortfall_s" => opts[:max_shortfall_s] || String.to_integer(duration),
          "handover_overlap_s" => Keyword.get(opts, :handover_overlap_s, 2)
        }
      end)

    if opts[:max_shortfall_s] do
      mission
    else
      update_in(mission, ["requests"], fn rs ->
        Enum.map(rs, fn r ->
          update_in(r, ~w(parameters site_service coverage), fn c ->
            seconds = Enum.sum(for [a, b] <- c["intervals"], do: b - a)
            Map.put(c, "max_shortfall_s", seconds)
          end)
        end)
      end)
    end
  end
end
