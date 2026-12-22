defmodule Orbital.MissionVerification.PlanValidation.SkipScope do
  @moduledoc "Reconstruct omitted runs from the parent schedule and the declared outcomes."

  def derive(parent, u) do
    ids = u["not_executed_request_ids"]

    if ids != [] do
      t = u["as_of_s"]
      source = parent["payload"]["inputs"]

      requests =
        for r <- source["mission"]["requests"], r["id"] in ids, into: %{} do
          {r["id"], if(t <= r["ends_at_s"] - r["duration_s"], do: "reopened", else: "expired")}
        end

      groups =
        parent["payload"]["report"]["activities"]
        |> Enum.filter(&(&1["starts_at_s"] < t))
        |> Enum.group_by(& &1["asset_id"])

      assets =
        for {id, acts} <- groups, Enum.any?(acts, &(&1["request_id"] in ids)), into: %{} do
          ordered = Enum.sort_by(acts, & &1["starts_at_s"])
          prefix = get_in(source, ["study", "saved_motion", "assets", id, "committed"])

          origin =
            if is_map(prefix),
              do: prefix["ends_at_s"],
              else: source["study"]["horizon"]["starts_at_s"]

          runs = Enum.chunk_by(ordered, &(&1["request_id"] in ids))

          windows =
            for {[a | _], i} <- Enum.with_index(runs), a["request_id"] in ids do
              start = if i == 0, do: origin, else: List.last(Enum.at(runs, i - 1))["ends_at_s"]
              next = List.first(Enum.at(runs, i + 1, []))

              %{
                "starts_at_s" => start,
                "ends_at_s" => next["starts_at_s"] || t,
                "reconverges_at_request_id" => next["request_id"] || :null
              }
            end

          disposition =
            if List.last(ordered)["request_id"] in ids,
              do: "recovered_to_declared_terminal",
              else: "reconverged_after_skip"

          skipped = for a <- ordered, a["request_id"] in ids, do: a["request_id"]

          {id,
           %{"disposition" => disposition, "windows" => windows, "skipped_request_ids" => skipped}}
        end

      %{"assets" => assets, "requests" => requests}
    end
  end

  def recovered(scope, id),
    do: scope["assets"][id]["disposition"] == "recovered_to_declared_terminal"

  def permissible?(parent, ids) do
    study = parent["payload"]["inputs"]["study"]

    not Enum.any?(ids, &Map.has_key?(study["continuations"] || %{}, &1)) and
      Enum.all?(get_in(study, ["saved_motion", "assets"]) || %{}, fn {_, c} ->
        Enum.all?(c["acquisitions"], fn {id, r} -> id not in ids or not r["strict"] end)
      end)
  end
end
