defmodule Orbital.MissionReference.PlanRevision.SkipScope do
  @moduledoc "Intervals where omitted services break the chain of saved acquisitions."

  def validate!(_, []), do: :ok

  def validate!(source, skipped) do
    motion_committed = get_in(source, ["study", "saved_motion", "assets"]) || %{}

    for {_, c} <- motion_committed, {id, r} <- c["acquisitions"], r["strict"] do
      if id in skipped,
        do:
          raise(
            ArgumentError,
            "a committed acquisition cannot be declared not executed without an abort contract"
          )
    end

    if Enum.any?(
         skipped,
         &Map.has_key?(source["study"]["continuations"] || %{}, &1)
       ),
       do: raise(ArgumentError, "a previously started activity cannot be declared not executed")

    :ok
  end

  def derive(_, _, []), do: %{}

  def derive(parent, t, skipped) do
    study = parent["payload"]["inputs"]["study"]
    skipped = MapSet.new(skipped)

    parent["payload"]["report"]["activities"]
    |> Enum.filter(&(&1["starts_at_s"] < t))
    |> Enum.group_by(& &1["asset_id"])
    |> Enum.flat_map(fn {id, activities} ->
      ordered = Enum.sort_by(activities, & &1["starts_at_s"])
      ids = for a <- ordered, MapSet.member?(skipped, a["request_id"]), do: a["request_id"]

      if ids == [] do
        []
      else
        prefix = get_in(study, ["saved_motion", "assets", id, "committed"])
        start = if is_map(prefix), do: prefix["ends_at_s"], else: study["horizon"]["starts_at_s"]
        windows = windows(ordered, skipped, start, t)

        disposition =
          if List.last(windows)["reconverges_at_request_id"] == :null,
            do: "recovered_to_declared_terminal",
            else: "reconverged_after_skip"

        [
          {id,
           %{"disposition" => disposition, "windows" => windows, "skipped_request_ids" => ids}}
        ]
      end
    end)
    |> Map.new()
  end

  defp windows([], _, _, _), do: []

  defp windows([a | rest], skipped, start, t) do
    if MapSet.member?(skipped, a["request_id"]) do
      case Enum.drop_while(rest, &MapSet.member?(skipped, &1["request_id"])) do
        [] ->
          [window(start, t, :null)]

        [next | tail] ->
          [
            window(start, next["starts_at_s"], next["request_id"])
            | windows(tail, skipped, next["ends_at_s"], t)
          ]
      end
    else
      windows(rest, skipped, a["ends_at_s"], t)
    end
  end

  defp window(start, stop, request),
    do: %{"starts_at_s" => start, "ends_at_s" => stop, "reconverges_at_request_id" => request}

  def recovered?(scope, id), do: scope[id]["disposition"] == "recovered_to_declared_terminal"

  def evidence(scope, mission, t) do
    skipped = MapSet.new(for {_, row} <- scope, id <- row["skipped_request_ids"], do: id)

    requests =
      for r <- mission["requests"], MapSet.member?(skipped, r["id"]), into: %{} do
        {r["id"], if(expired?(r, t), do: "expired", else: "reopened")}
      end

    %{"assets" => scope, "requests" => requests}
  end

  def expired?(request, t), do: request["ends_at_s"] - request["duration_s"] < t
end
