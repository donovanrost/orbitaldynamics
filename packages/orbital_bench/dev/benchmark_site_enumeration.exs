# Run in a fresh VM. This exercises the screen independently of planner admission and scheduling.
alias Orbital.Foundation.Vector3
alias Orbital.MissionReference.{ConstellationScaling, ReferenceMission}
alias Orbital.MissionReference.ReferenceResolution.{RefinedScreen, SiteIndex}

{mission, _study} = ConstellationScaling.fleet_inputs!("illumination", 32)
prepared = ReferenceMission.prepare_anchors!(%{mission | "sample_step_s" => 1, "max_step_s" => 1})
template = hd(prepared.requests)

requests =
  for index <- 1..2000 do
    target = %{
      template.subject
      | latitude_deg: rem(index * 37, 141) - 70,
        longitude_deg: rem(index * 137, 360) - 180
    }

    %{template | id: "site-#{index}", subject: target}
  end

Code.ensure_loaded!(SiteIndex)
trace = fn probe -> 1 = :erlang.trace_pattern(probe, true, [:call_count]) end

count = fn probe ->
  {:call_count, n} = :erlang.trace_info(probe, :call_count)
  n
end

trace.({SiteIndex, :visible?, 4})
trace.({SiteIndex, :query, 5})

{build_us, {sampler, lookup, _, _}} =
  :timer.tc(fn ->
    RefinedScreen.projectable!(prepared.assets, 1, prepared.context, false, requests)
  end)

policy = %{summarize_empty_intervals: false, reference_screen: lookup, state_at: sampler}

{indexed_us, indexed} =
  :timer.tc(fn ->
    select = RefinedScreen.request_selector(policy, prepared.assets, requests, prepared.context)
    for asset <- prepared.assets, do: Enum.map(select.(asset), & &1.id)
  end)

session = %{scene: prepared.context}
trace.({Vector3, :dot, 2})

{exhaustive_us, exhaustive} =
  :timer.tc(fn ->
    for asset <- prepared.assets do
      for request <- requests,
          is_nil(RefinedScreen.exclusion(lookup, sampler, asset, session, request)),
          do: request.id
    end
  end)

unless indexed == exhaustive, do: raise("indexed enumeration differs from exhaustive screening")

IO.puts(
  :json.encode(%{
    sites: length(requests),
    assets: length(prepared.assets),
    candidate_pairs: Enum.sum(Enum.map(indexed, &length/1)),
    indexed_site_checks: count.({SiteIndex, :visible?, 4}),
    tree_node_visits: count.({SiteIndex, :query, 5}),
    exhaustive_site_checks: count.({Vector3, :dot, 2}),
    index_and_bounds_us: build_us,
    indexed_enumeration_us: indexed_us,
    exhaustive_enumeration_us: exhaustive_us
  })
)
