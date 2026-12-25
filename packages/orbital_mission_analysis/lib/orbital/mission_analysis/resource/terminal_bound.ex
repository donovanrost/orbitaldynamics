defmodule Orbital.MissionAnalysis.Resource.TerminalBound do
  @moduledoc false
  alias Orbital.Foundation.Epoch
  alias Orbital.MissionAnalysis.{Budget, Screening}
  alias Orbital.MissionAnalysis.Resource.{Battery, Generation.SolarArray}

  @roundoff 64 * 2.220446049250313e-16

  # Only an original, final hold may end with a proof instead of a state.
  # Booked sweeps have no proposal workspace. Multi-model replay and full
  # traces always require the real end state.
  def prepare(
        [%{session: %{generation_session: %{electrical: _}}, initial: %{"arrays" => _}}] = models,
        _,
        _,
        _,
        _,
        _,
        _
      ) do
    Budget.count_stage("electrical_terminal_bound_declined")
    models
  end

  def prepare(
        [
          %{session: %{storage: :energy}, strategy: %{battery: ctx}, initial: %{"arrays" => _}} =
            model
        ] = models,
        asset,
        segments,
        policy,
        sample,
        %{idle_battery_source: {sample, refinement}} = cache,
        idle?
      )
      when not is_nil(ctx) do
    with %{scope: "terminal", phase: "hold", stop: stop} = segment <- List.last(segments),
         true <- stop == Epoch.to_seconds(policy.horizon.stop),
         true <- not idle? or length(segments) == 1,
         true <- idle? or cache[:battery_checkpoints] == true,
         %{chord: chord} = energy <-
           if(idle?,
             do: Screening.terminal_energy(refinement, asset, policy, cache),
             else: get_in(cache, [:proposal_bounds, asset.id, :energy])
           ),
         cone when not is_nil(cone) <-
           SolarArray.terminal_cone(chord) do
      tail = %{
        segment: segment,
        energy: energy,
        cone: cone,
        audit:
          cache[:audit_terminal_bounds] ||
            Application.get_env(:orbital_mission_analysis, :audit_terminal_bounds, false)
      }

      [put_in(model, [:strategy, :battery, :tail], tail)]
    else
      _ -> models
    end
  end

  def prepare(models, _, _, _, _, _, _), do: models

  def probe(%{tail: %{segment: s} = tail, model: m}, s, {_, nil}, grid, acc, load) do
    energy = tail.energy

    cond do
      acc.first_issue != :null ->
        nil

      grid.width / 2 + energy.guard > energy.erosion ->
        decline(:mesh)

      m.discharge_limit != nil and load > m.discharge_limit ->
        decline(:discharge)

      true ->
        Budget.count_stage("array_tail_attempts")
        tail.cone
    end
  end

  def probe(_, _, _, _, _, _), do: nil

  def decline(reason) do
    Budget.count_stage("array_tail_declined_#{reason}")
    nil
  end

  def certify(ctx, grid, acc, load, floors) do
    %{segment: s, energy: e} = ctx.tail
    solar = ctx.session.generation_session
    {panels, watts} = SolarArray.terminal_power(solar, e.chord, floors)

    phase = %{
      "starts_at_s" => acc.last,
      "ends_at_s" => s.stop,
      "load_w" => load,
      "minimum_lit_generation_w" => watts
    }

    initial = acc.state["energy_wh"]

    {_, {minimum, _, ending, lit}} =
      Battery.phase_bounds(ctx.session, [phase], e.runs, acc.last, initial)

    hours = (s.stop - acc.last) / 3600

    slack =
      @roundoff * (grid.requested + 2 * e.cells + 3) *
        (1 + ctx.model.capacity + hours * (load / ctx.model.discharge + e.peak))

    if minimum - slack > ctx.model.reserve do
      Budget.count_stage("array_tail_certificates")

      %{
        "method" => "terminal_hold_lower_bound",
        "enclosed_at_s" => acc.last,
        "transient_s" => acc.last - s.start,
        "ends_at_s" => s.stop,
        "energy_at_enclosure_wh" => initial,
        "minimum_lit_generation_w" => watts,
        "credited_sunlight_s" => lit,
        "panels" => panels,
        "load_w" => load,
        "midpoint_erosion_s" => e.erosion,
        "roundoff_allowance_wh" => slack,
        "lower_energy_wh" => min(acc.extrema["energy_wh"]["min"], minimum - slack),
        "tail_lower_energy_wh" => minimum - slack,
        "end_lower_energy_wh" => ending - slack
      }
    else
      decline(:reserve)
    end
  end

  # Retain only the proof in the accepted route ledger. An exact level
  # needs no duplicate samples or final state in this summary.
  def ledger([%{"resolution_status" => "certified_by_terminal_bound", "levels" => levels}]) do
    methods =
      Enum.map(levels, fn level ->
        proof = level["reserve_certificate"] || %{"method" => "sampled_full_timeline"}
        Map.put(proof, "sample_step_s", level["sample_step_s"])
      end)

    %{"method" => "terminal_hold_lower_bound", "levels" => methods}
  end

  def ledger(_), do: %{"method" => "sampled_full_timeline"}

  def audit!(%{count: n, stop: nil, low: {low, _}, energy: {last, _}}, n, proof) do
    gap = min(low - proof["tail_lower_energy_wh"], last - proof["end_lower_energy_wh"])
    if gap < 0, do: raise("terminal reserve bound exceeded exact replay by #{-gap} Wh")
    Budget.count_stage("array_tail_audited")
    seconds = proof["transient_s"]
    Budget.count_stage("array_tail_audit_seconds_#{round(seconds)}")
    Budget.peak_stage("array_tail_audit_max_s", seconds)
    Budget.peak_stage("array_tail_negative_gap_wh", -gap)
  end

  def audit!(_, _, _), do: raise("exact replay did not confirm the terminal hold enclosure")
end
