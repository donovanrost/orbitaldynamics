defmodule Orbital.MissionReference.Path.Reference do
  @moduledoc false
  alias Orbital.{
    MissionAnalysis.Path.Policy,
    MissionAnalysis.Path.Checks.Angular,
    Reflector.Path.Checks.ReflectedBeam
  }

  alias Orbital.MissionAnalysis.Support, as: S

  def policy!(config, compact \\ false) do
    S.fields!(
      config,
      ~w(assets sample_steps_s max_evaluations max_samples_per_segment) ++
        Enum.filter(~w(reuse_sun_checks max_cached_results), &Map.has_key?(config, &1)),
      "path policy"
    )

    assets =
      Map.new(config["assets"], fn {id, a} ->
        S.fields!(a, ~w(activity_modes transition_mode modes rules), "asset path policy")

        rules =
          Enum.map(a["rules"], fn r ->
            S.fields!(r, ~w(id model configuration), "reference path rule")

            module =
              case r["model"] do
                "angular" -> Angular
                "reflected_beam" -> ReflectedBeam
                _ -> raise ArgumentError, "unsupported reference path rule"
              end

            %{id: r["id"], module: module, configuration: r["configuration"]}
          end)

        {id,
         %{
           activity_modes: a["activity_modes"],
           transition_mode: a["transition_mode"],
           modes: a["modes"],
           rules: rules
         }}
      end)

    Policy.new!(assets,
      compact_replay: compact,
      max_cached_results: config["max_cached_results"],
      reuse_sun_checks: Map.get(config, "reuse_sun_checks", false),
      sample_steps_s: config["sample_steps_s"],
      max_evaluations: config["max_evaluations"],
      max_samples_per_segment: config["max_samples_per_segment"]
    )
  end
end
