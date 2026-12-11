defmodule Orbital.MissionAnalysis.Path.Policy do
  @moduledoc "Declared per-asset rules and modes, tested at multiple bounded path cadences."
  alias Orbital.Foundation.Arguments
  alias Orbital.Artifact.JsonSafety
  @enforce_keys [:assets, :sample_steps_s, :max_evaluations, :max_samples_per_segment]
  defstruct @enforce_keys ++
              [reuse_sun_checks: false, max_cached_results: nil, compact_replay: false]

  def new!(assets, opts) when is_map(assets) do
    keys = ~w(sample_steps_s max_evaluations max_samples_per_segment)a

    unless Keyword.keyword?(opts) and
             Enum.sort(
               Keyword.keys(opts) -- [:reuse_sun_checks, :max_cached_results, :compact_replay]
             ) ==
               Enum.sort(keys),
           do: raise(ArgumentError, "explicit path sampling and budgets required")

    compact = Keyword.get(opts, :compact_replay, false)
    unless is_boolean(compact), do: raise(ArgumentError, "invalid compact replay flag")
    reuse = Keyword.get(opts, :reuse_sun_checks, false)
    unless is_boolean(reuse), do: raise(ArgumentError, "reuse_sun_checks must be boolean")
    steps = opts[:sample_steps_s]

    unless is_list(steps) and length(steps) in 1..6,
      do: raise(ArgumentError, "1..6 path sample steps required")

    steps = Enum.map(steps, &Arguments.number!(&1, "path sample step", 0.000001, 1.0e6))

    if length(Enum.uniq(steps)) != length(steps),
      do: raise(ArgumentError, "path sample steps must be distinct")

    {assets, _bindings} =
      Enum.map_reduce(assets, %{}, fn {id, a}, bindings ->
        Arguments.id!(id)

        unless Enum.sort(Map.keys(a)) ==
                 Enum.sort(~w(activity_modes transition_mode modes rules)a),
               do:
                 raise(
                   ArgumentError,
                   "explicit activity modes, transition mode and rules required"
                 )

        {modes, bindings} = validate_bindings(a.activity_modes, bindings)
        Arguments.id!(a.transition_mode)
        unless is_map(a.modes), do: raise(ArgumentError, "explicit mode registry required")

        registry =
          Map.new(a.modes, fn {name, parameters} ->
            Arguments.id!(name)
            unless is_map(parameters), do: raise(ArgumentError, "mode parameters must be maps")
            {name, JsonSafety.normalize_input!(parameters, "mode parameters")}
          end)

        unless is_list(a.rules) and length(a.rules) in 1..32,
          do: raise(ArgumentError, "1..32 path rules required per asset")

        rules =
          Enum.map(a.rules, fn r ->
            unless Enum.sort(Map.keys(r)) == Enum.sort(~w(id module configuration)a),
              do: raise(ArgumentError, "invalid path rule fields")

            Arguments.id!(r.id)

            unless is_atom(r.module) and Code.ensure_loaded?(r.module) and
                     function_exported?(r.module, :prepare, 3) and
                     function_exported?(r.module, :evaluate, 4),
                   do: raise(ArgumentError, "path rule must implement Path.Check")

            unless is_map(r.configuration),
              do: raise(ArgumentError, "path rule configuration must be a map")

            %{
              r
              | configuration:
                  JsonSafety.normalize_input!(r.configuration, "path rule configuration")
            }
          end)

        unless length(Enum.uniq_by(rules, & &1.id)) == length(rules),
          do: raise(ArgumentError, "duplicate path rule IDs")

        {{id,
          %{
            activity_modes: modes,
            transition_mode: a.transition_mode,
            modes: registry,
            rules: rules
          }}, bindings}
      end)

    cache_limit = opts[:max_cached_results]
    if cache_limit != nil, do: integer!(cache_limit, "max_cached_results", 1_000_000)

    evaluation_limit =
      cond do
        compact -> Orbital.MissionAnalysis.Admission.integer_limit()
        cache_limit -> 100_000_000
        true -> 1_000_000
      end

    %__MODULE__{
      assets: Map.new(assets),
      compact_replay: compact,
      reuse_sun_checks: reuse,
      sample_steps_s: Enum.sort(steps, :desc),
      max_cached_results: cache_limit,
      max_evaluations: integer!(opts[:max_evaluations], "max_evaluations", evaluation_limit),
      max_samples_per_segment:
        integer!(
          opts[:max_samples_per_segment],
          "max_samples_per_segment",
          if(compact, do: 1_000_000, else: 10_000)
        )
    }
  end

  # Many spacecraft use the same request-to-mode table. Validate it once per
  # policy construction, then keep the immutable map shared across assets.
  defp validate_bindings(modes, bindings) do
    case Map.fetch(bindings, modes) do
      {:ok, validated} ->
        {validated, bindings}

      :error ->
        validated =
          if is_map(modes) and not is_struct(modes) do
            Enum.each(modes, fn {r, m} ->
              Arguments.id!(r)
              Arguments.id!(m)
            end)

            modes
          else
            Map.new(modes, fn {r, m} -> {Arguments.id!(r), Arguments.id!(m)} end)
          end

        {validated, Map.put(bindings, modes, validated)}
    end
  end

  def validate!(%__MODULE__{} = p),
    do:
      new!(p.assets,
        compact_replay: p.compact_replay,
        reuse_sun_checks: p.reuse_sun_checks,
        max_cached_results: Map.get(p, :max_cached_results),
        sample_steps_s: p.sample_steps_s,
        max_evaluations: p.max_evaluations,
        max_samples_per_segment: p.max_samples_per_segment
      )

  defp integer!(value, label, maximum) do
    unless is_integer(value) and value in 1..maximum,
      do: raise(ArgumentError, "#{label} must be 1..#{maximum}")

    value
  end

  def describe(p),
    do:
      Map.merge(if(p.reuse_sun_checks, do: %{"reuse_sun_checks" => true}, else: %{}), %{
        "sample_steps_s" => p.sample_steps_s,
        "max_evaluations" => p.max_evaluations,
        "max_samples_per_segment" => p.max_samples_per_segment,
        "assets" =>
          Map.new(p.assets, fn {id, a} ->
            {id,
             %{
               "activity_modes" => a.activity_modes,
               "modes" => a.modes,
               "transition_mode" => a.transition_mode,
               "rules" =>
                 Enum.map(a.rules, fn r ->
                   %{
                     "id" => r.id,
                     "module" => Orbital.Artifact.Identifier.of(r.module),
                     "configuration" => r.configuration
                   }
                 end)
             }}
          end),
        "limits" => [
          "only declared rules at tested epochs; continuous violations may remain undetected",
          "all tested cadences gate selection; a violation on any tested grid vetoes the candidate",
          "payload mode switches are instantaneous declared assumptions, not validated mechanisms or switch latency",
          "coverage is segment-local; terminal and idle coverage requires an explicit attitude horizon and is reported separately"
        ]
      })
      |> then(fn report ->
        if p.max_cached_results,
          do: Map.put(report, "max_cached_results", p.max_cached_results),
          else: report
      end)
end
