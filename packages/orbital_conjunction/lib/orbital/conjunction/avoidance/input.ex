defmodule Orbital.Conjunction.Avoidance.Input do
  @moduledoc false
  alias Orbital.Astro.Scenario
  alias Orbital.Astro.Propagators.Numerical.{DOP853, Gravity}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, Vector3}
  alias Orbital.Conjunction.{Cdm, CloseApproach}
  alias Orbital.Conjunction.Avoidance.Arc

  @defaults %{
    directions: [{1, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, -1, 0}, {0, 0, 1}, {0, 0, -1}],
    gates: {0, 0, 0, 0},
    thrust_n: nil,
    earliest_s: 0,
    blackouts_s: [],
    impact_s: [],
    pc3d: false,
    max_half_width_s: 10,
    max_trials: 32,
    max_samples: 100_000,
    integrator: {DOP853, [max_step_s: 120]},
    catalog: nil
  }
  @required ~w(scenario primary_covariance secondary secondary_covariance radius_km forces reference_s window_s threshold burns_s grid_m_s isp_s)a

  def prepare(opts) when is_map(opts) do
    ensure(
      Map.keys(opts) --
        (@required ++ Map.keys(@defaults) ++ [:cdm, :frame_provider, :spacecraft, :duration_s]) ==
        [],
      :unknown_option
    )

    c = source(Map.merge(@defaults, opts))
    ensure(Enum.all?(@required, &Map.has_key?(c, &1)), :missing_input)
    %Scenario{initial_state: p, spacecraft: sc, duration_s: stop} = c.scenario
    %StateVector{} = s = c.secondary

    ensure(
      c.scenario.central_body == CentralBody.earth() and c.scenario.maneuvers == [] and
        sc.dry_mass_kg > 0,
      :invalid_scenario
    )

    ensure(
      p.frame == s.frame and
        p.frame in [
          Frame.gcrf(),
          Frame.earth_inertial_j2000(),
          Frame.teme(),
          Frame.mod(),
          Frame.tod(),
          Frame.mod_fk5(),
          Frame.tod_fk5()
        ],
      :frame_mismatch
    )

    {lo, hi} = c.window_s

    ensure(
      is_number(lo) and is_number(hi) and is_number(c.reference_s) and 0 < lo and
        lo < c.reference_s and c.reference_s < hi and hi <= stop and
        p.epoch.scale == s.epoch.scale and
        abs(Epoch.diff(s.epoch, p.epoch) - c.reference_s) < 1.0e-7,
      :invalid_encounter_window
    )

    ensure(
      c.pc3d == false or
        (match?({:pc, _}, c.threshold) and not is_nil(c.pc3d) and
           Orbital.Conjunction.Pc3D.valid?(c.pc3d)),
      :invalid_pc3d
    )

    ensure(
      valid_threshold?(c.threshold) and positive(c.radius_km) and positive(c.max_half_width_s),
      :invalid_threshold
    )

    ensure(
      positive(c.isp_s) and (is_nil(c.thrust_n) or positive(c.thrust_n)) and
        tuple_size(c.gates) == 4 and
        Enum.all?(Tuple.to_list(c.gates), &(is_number(&1) and &1 >= 0)),
      :invalid_propulsion
    )

    ensure(
      ordered(c.burns_s) and hd(c.burns_s) >= 0 and List.last(c.burns_s) < lo and
        ordered(c.grid_m_s) and
        hd(c.grid_m_s) > 0 and is_list(c.directions) and c.directions != [] and
        Enum.all?(c.directions, &(Vector3.valid?(&1) and abs(Vector3.norm(&1) - 1) < 1.0e-10)),
      :invalid_candidates
    )

    ensure(
      is_integer(c.max_trials) and c.max_trials > 0 and is_integer(c.max_samples) and
        length(c.burns_s) * length(c.directions) * length(c.grid_m_s) <= c.max_samples,
      :evaluation_budget
    )

    ensure(
      is_number(c.earliest_s) and
        Enum.all?(c.impact_s, &(is_number(&1) and &1 >= hi and &1 <= stop)) and
        Enum.all?(c.blackouts_s, fn {a, b} -> is_number(a) and is_number(b) and a <= b end),
      :invalid_timeline
    )

    {DOP853, settings} = c.integrator
    settings = Keyword.put_new(settings, :retain_steps, 65536)

    ensure(
      settings[:retain_steps] > 0 and is_list(c.forces) and c.forces != [],
      :invalid_dynamics
    )

    pc3d =
      if c.pc3d do
        options = if c.pc3d == true, do: [], else: c.pc3d

        options
        |> Keyword.put_new(:mode, :triggered)
        |> Keyword.put(:long_encounter_s, c.max_half_width_s)
      end

    %{c | pc3d: pc3d, integrator: {DOP853, settings}, catalog: catalog(c.catalog, c, p)}
  end

  defp source(%{cdm: msg} = c) do
    opts =
      Map.take(c, [:radius_km, :frame_provider])
      |> Map.to_list()
      |> Keyword.put(:offset_variation, true)

    {p, cp, s, cs, r, source} = Arc.take(Cdm.inputs(msg, opts))

    ensure(
      not Map.has_key?(c, :secondary) and not Map.has_key?(c, :secondary_covariance),
      :ambiguous_secondary
    )

    c =
      Map.merge(c, %{secondary: s, secondary_covariance: cs, radius_km: r, radius_source: source})

    if Map.has_key?(c, :scenario) do
      ensure(p.frame == c.scenario.initial_state.frame, :cdm_primary_frame)
      Map.merge(c, %{reconstruction: :none, primary_reference: p})
    else
      ensure(
        not Map.has_key?(c, :forces) and not Map.has_key?(c, :primary_covariance) and
          positive(c.reference_s),
        :ambiguous_reconstruction
      )

      initial = Arc.reverse(p, c.reference_s)
      scenario = Scenario.new!(:reconstructed, c.spacecraft, initial, duration_s: c.duration_s)

      Map.merge(c, %{
        scenario: scenario,
        primary_reference: p,
        primary_covariance: cp,
        forces: [{Gravity, [degree: 0]}],
        reconstruction: :two_body
      })
    end
  end

  defp source(c), do: Map.merge(c, %{reconstruction: :none, radius_source: :caller})

  defp catalog(nil, _, _), do: nil

  defp catalog(cat, c, p) do
    ensure(cat.frame == p.frame, :catalog_frame)

    times =
      Enum.map(cat.epochs, fn e ->
        ensure(e.scale == p.epoch.scale, :catalog_time_scale)
        Epoch.diff(e, p.epoch)
      end)

    prepared = CloseApproach.prepare(cat, times) |> Arc.take()

    ensure(
      hd(times) >= 0 and hd(times) <= hd(c.burns_s) and List.last(times) >= elem(c.window_s, 1) and
        List.last(times) <= c.scenario.duration_s and
        Enum.all?(c.burns_s, fn t -> Enum.any?(times, &(&1 == t)) end),
      :catalog_coverage
    )

    prepared
  end

  defp valid_threshold?({:pc, p}), do: positive(p) and p <= 1
  defp valid_threshold?({:miss_km, m}), do: positive(m)
  defp valid_threshold?(_), do: false

  defp ordered([_ | _] = l),
    do: Enum.all?(l, &is_number/1) and Enum.all?(Enum.zip(l, tl(l)), fn {x, y} -> x < y end)

  defp ordered(_), do: false
  defp positive(n), do: is_number(n) and n > 0
  defp ensure(true, _), do: :ok
  defp ensure(false, r), do: throw({:trade, r})
end
