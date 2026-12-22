# Post-run audit in a separate VM. Leave decoding and checksum validation to
# the library and stream implicit skips in discovery order to the caller.
Code.require_file("refined_fleet_digest.exs", __DIR__)

alias Orbital.MissionAnalysis.ReportStream

[path, skips] = System.argv()

head =
  File.open!(skips, [:write, :binary, :raw, :delayed_write], fn io ->
    visit = fn row ->
      if row["disposition"] == "outside_route" do
        :ok = :file.write(io, [:json.encode(Map.take(row, ~w(asset_id request_id id))), "\n"])
      end
    end

    if File.dir?(path) do
      {head, _} =
        ReportStream.Directory.reduce!(path, nil, fn row, _ -> visit.(row) end, :head)

      head
    else
      {head, _, _} = ReportStream.read_file!(path, {:head, visit})
      head
    end
  end)

planning = head["attitude_planning"]

statuses =
  Map.new(~w(horizon_coverage resource_feasibility), fn key ->
    assets = get_in(planning, [key, "assets"]) || %{}
    {key, Map.new(assets, fn {id, asset} -> {id, asset["status"]} end)}
  end)

choices =
  Enum.map(head["selection_decisions"], fn decision ->
    {assessment, fields} = Map.pop(decision, "attitude_assessment")

    attempts =
      for attempt <- if(is_map(assessment), do: assessment["attempts"] || [], else: []) do
        Enum.map(~w(start_s status reason), &Map.get(attempt, &1, :null))
      end

    Map.put(fields, "attempts", attempts)
  end)

# Recount lit steps independently of the search ledger, including the
# shorter terminal step. Every span has a constant set of contributors.
for {id, %{"coverage" => _, "spans" => spans} = site} <- head["site_service"] do
  target = site["target"]["value"]
  time =
    Enum.sum(
      for span <- spans,
          [{a, x}, {b, y}] <- Enum.chunk_every(Enum.zip(span["times_s"], span["sums"]), 2, 1, :discard),
          min(x, y) >= target,
          do: b - a
    )

  if abs(time - head["scheduling_search"]["demand"]["credited_s"][id]) > 1.0e-7,
    do: raise("published coverage disagrees with sample sums")
end

IO.binwrite(
  :json.encode(%{
    statuses: statuses,
    site_bytes: :erlang.external_size(head["site_service"]),
    activity_bytes: :erlang.external_size(head["activities"]),
    truncations: Map.new(head["site_service"], fn {id, s} -> {id, s["coverage"]["truncated"] || []} end),
    coverage: get_in(head, ~w(scheduling_search demand coverage)) || :null,
    site_search: get_in(head, ["scheduling_search", "site_search"]) || :null,
    credit: get_in(head,["scheduling_search","demand","credited_s"]),
    peaks: for({_,site} <- head["site_service"], span <- site["spans"], do: Enum.max(span["sums"])),
    sets: Enum.frequencies(for {_,site} <- head["site_service"], span <- site["spans"], do: Integer.to_string(length(span["contributors"]))),
    bookings:
      Enum.map(head["activities"], &Map.take(&1, ~w(asset_id request_id starts_at_s ends_at_s))),
    choices: choices,
    physics_sha256: RefinedFleetDigest.physics(planning)
  })
)
