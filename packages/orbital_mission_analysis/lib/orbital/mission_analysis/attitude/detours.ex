defmodule Orbital.MissionAnalysis.Attitude.Detours do
  @moduledoc false
  alias Orbital.Attitude.Motion.KeepOut
  alias Orbital.MissionAnalysis.{Budget, Screening}
  alias Orbital.MissionAnalysis.Path.Checks.Angular

  def declare(a, path, id, value) do
    available =
      for %{module: Angular, id: name} <- (path && get_in(path.assets, [id, :rules])) || [],
          do: name

    ids = if value == true, do: available, else: value

    unless is_list(ids) and ids != [] and Enum.uniq(ids) == ids and ids -- available == [],
      do:
        raise(
          ArgumentError,
          "keep_out_detours requires true or unique angular rule ids on this asset"
        )

    Map.put(a, :keep_out_detours, value)
  end

  def bind(runtime, refinement, state_at) do
    {policy, bytes} =
      Enum.reduce(runtime.policy.assets, {runtime.policy, 0}, fn
        {id, %{keep_out_detours: _}}, {policy, bytes} ->
          {bound, size} =
            bind_provider(
              policy,
              runtime.assets[id],
              runtime.initial_cache.path,
              refinement,
              state_at
            )

          {bound, bytes + size}

        _, acc ->
          acc
      end)

    runtime = %{runtime | policy: policy}

    if bytes > 0,
      do: put_in(runtime, [:initial_cache, :detour_provider_bytes], bytes),
      else: runtime
  end

  def bind_asset(policy, asset, path, refinement, state_at) do
    {policy, _} = bind_provider(policy, asset, path, refinement, state_at)
    policy
  end

  defp bind_provider(policy, asset, path, refinement, state_at) do
    id = asset.id

    if selection = policy.assets[id][:keep_out_detours] do
      rules =
        for %{module: Angular, id: name} <- path.policy.assets[id].rules,
            selection == true or name in selection,
            do: {name, path.sessions[{id, name}].session}

      {set, bytes} =
        Budget.time_stage("keep_out_prepare", fn ->
          cells =
            if Enum.any?(rules, fn {_, s} -> s.kind in ["body_limb", "moon_limb"] end) do
              scene = Enum.find_value(rules, fn {_, s} -> s.scene end)
              data = refinement && Screening.position_cells(refinement, asset, scene)

              unless is_binary(data) and byte_size(data) > 0,
                do:
                  raise(
                    ArgumentError,
                    "limb detours require a trusted position-cell source with limb_intervals"
                  )

              Budget.count_stage("keep_out_provider_bytes", byte_size(data))
              data
            end

          cones =
            for {name, s} <- rules do
              ref = Angular.cone_reference(s, cells, fn epoch -> state_at.(asset, epoch) end)
              %{id: name, axis: s.axis, low: s.low, high: s.high, reference: ref}
            end

          set = KeepOut.new!(cones, inconclusive: :defer, instrument: &__MODULE__.measure/2)
          {set, if(cells, do: byte_size(cells), else: 0)}
        end)

      reusable =
        Enum.all?(rules, fn {_, s} ->
          s.kind == "inertial" or Orbital.Astro.Environment.Provider.deterministic?(s.scene)
        end)

      {update_in(policy.assets[id], &Map.merge(&1, %{keep_out: set, detour_reuse: reusable})),
       bytes}
    else
      {policy, 0}
    end
  end

  def measure(:search_reference, work), do: Budget.time_stage("keep_out_search_reference", work)

  def measure(:search, work) do
    Budget.count_stage("keep_out_search_count")
    result = Budget.time_stage("keep_out_search", work)

    outcome =
      cond do
        result.best -> "found"
        result.fits or is_nil(result.fastest) -> "exhausted"
        true -> "no_fit"
      end

    Budget.count_stage("keep_out_search_" <> outcome)
    result
  end

  def measure(:plan, work) do
    {status, p} = result = Budget.time_stage("keep_out_plan", work)

    outcome =
      if status == :infeasible,
        do: "refused_" <> p["reason"],
        else: get_in(p, ["keep_out", "status"]) || "clear"

    Budget.count_stage("keep_out_" <> outcome <> "_count")
    result
  end

  def count_attempt({status, reason, details, _}) when is_map(details) do
    if Enum.any?(["incoming", "outgoing"], fn side ->
         match?(%{"keep_out" => %{"status" => "detoured"}}, details[side])
       end) do
      outcome =
        cond do
          status == :ok -> "selected"
          is_atom(reason) -> Atom.to_string(reason)
          true -> "tracking"
        end

      Budget.count_stage("keep_out_attempt_" <> outcome)
    end
  end

  def count_attempt(_), do: :ok

  def summarize(report, policy, decisions) do
    if Enum.any?(policy.assets, fn {_, a} -> Map.has_key?(a, :keep_out_detours) end) do
      terminal =
        case report["horizon_coverage"] do
          %{"assets" => assets} -> for {_, a} <- assets, m = a["terminal_motion"], do: m
          _ -> []
        end

      rows = for plan <- report["transitions"] ++ terminal, e = plan["keep_out"], do: e
      changed = Enum.filter(rows, &(&1["status"] == "detoured"))
      margins = Enum.flat_map(changed, &Map.values(&1["clearance_deg"]))

      refused =
        for decision <- decisions,
            %{"attempts" => attempts} <- [decision["attitude_assessment"]],
            attempt <- attempts,
            side <- ["incoming", "outgoing"],
            %{"keep_out" => %{"status" => "refused", "reason" => reason}} <- [attempt[side]],
            do: reason

      Map.put(report, "keep_out_summary", %{
        "retained_refusals_by_reason" => Enum.frequencies(refused),
        "detoured" => length(changed),
        "deferred" => Enum.count(rows, &(&1["status"] == "deferred")),
        "park_fallbacks" => Enum.count(rows, &Map.has_key?(&1, "park_fallback")),
        "duration_changes_s" =>
          Enum.sort(Enum.map(changed, &(&1["required_s"] - &1["fixed_required_s"]))),
        "minimum_clearance_deg" => Enum.min(margins, fn -> :null end)
      })
    else
      report
    end
  end
end
