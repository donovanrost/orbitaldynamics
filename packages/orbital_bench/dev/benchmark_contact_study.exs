# Run from packages/orbital_bench. The checked-in ephemeris covers this synthetic day.
alias Orbital.MissionAnalysis.Budget

alias Orbital.MissionReference.{
  Attitude.Reference,
  ContactReplay,
  ContactStudy,
  PlanRevision.Snapshot,
  TransceiverStudy
}

alias Orbital.MissionVerification.PlanValidation.{Checker, Contacts}

spk = File.read!("../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp")

for kind <- [:geo, :mixed, :saturated] do
  {mission, study} = ContactStudy.inputs!(spk, kind)
  controls = Keyword.delete(TransceiverStudy.options(mission), :verification_sink)

  {{report, times}, stages} =
    Budget.with_stage_times(fn -> Reference.run_profiled!(mission, study, controls) end)

  inputs = %{"mission" => mission, "study" => study, "service_unavailable_asset_ids" => []}
  {source, :ok} = :timer.tc(fn -> ContactReplay.verify!(mission, study, report) end)
  {audit, :ok} = :timer.tc(fn -> Contacts.verify(inputs, report) end)
  snapshot = Snapshot.new!(inputs, report)
  {check, %{"status" => "passed"}} = :timer.tc(fn -> Checker.snapshot(snapshot) end)
  ledger = report["contact_allocation"]

  IO.puts(
    :json.encode(%{
      study: kind,
      discovery_ms: times["opportunity_generation_ms"],
      scheduling_ms: times["scheduling_ms"],
      physical_trials_ms: stages["contact_physical_trials"],
      source_replay_ms: source / 1000,
      rf_audit_ms: audit / 1000,
      snapshot_ms: check / 1000,
      terminal: ledger["terminals"]["gateway"],
      unmet_bit: Enum.sum_by(ledger["demands"], fn {_, d} -> d["unmet"] end)
    })
  )
end

# Hold the asset, site, resource controls and highest clock fixed. Change
# only the number of independently discovered operating points.
{mission, study} = ContactStudy.inputs!(spk, :geo)
[asset | _] = mission["assets"]
id = asset["id"]

one =
  Enum.reduce(
    [
      ~w(horizon terminals),
      ~w(resources assets),
      ~w(path_constraints assets),
      ~w(attitude assets),
      ~w(contact_plan assets)
    ],
    study,
    fn path, s -> update_in(s, path, &Map.take(&1, [id])) end
  )

for count <- [1, 4, 4, 1] do
  requests =
    Enum.take(mission["requests"], count)
    |> Enum.with_index(fn q, i ->
      q
      |> put_in(~w(parameters terminal_g_over_t_db_k), 35)
      |> put_in(~w(parameters transmission symbol_rates_sps), [250_000 - i * 50_000])
    end)

  m = %{mission | "assets" => [asset], "requests" => requests}
  members = Enum.map(requests, & &1["id"])
  demand = Map.put(one["contact_plan"]["demands"]["request-1"], "members", members)

  s =
    one
    |> put_in(~w(contact_plan demands), %{"radio" => demand})
    |> update_in(["path_constraints", "assets", id, "activity_modes"], &Map.take(&1, members))

  {report, times} = Reference.run_profiled!(m, s, TransceiverStudy.options(m))
  true = report["contact_allocation"]["demands"]["radio"]["met"]

  IO.puts(
    :json.encode(%{
      clocks: count,
      discovery_ms: times["opportunity_generation_ms"],
      evaluations: report["sparse_discovery"]["opportunity_evaluation_count"]
    })
  )
end
