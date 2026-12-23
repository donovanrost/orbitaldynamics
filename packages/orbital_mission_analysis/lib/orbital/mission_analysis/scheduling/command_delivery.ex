defmodule Orbital.MissionAnalysis.Scheduling.CommandDelivery do
  @moduledoc """
  Bounded command-delivery gate: allocates declared command contacts against station and
  spacecraft capacity, then holds each service until its command can be on board. Feasibility
  only; nothing is reserved or transmitted.
  """
  alias Orbital.Foundation.Arguments
  alias Orbital.MissionAnalysis.CommandLimits
  alias Orbital.MissionAnalysis.Support, as: S

  @max_contacts CommandLimits.max_contacts()
  @max_calendar CommandLimits.max_calendar()
  @max_requirements CommandLimits.max_requirements()

  defdelegate max_contacts, to: CommandLimits
  defdelegate max_calendar, to: CommandLimits
  defdelegate max_requirements, to: CommandLimits

  def validate!(nil), do: nil

  def validate!(c) do
    S.fields!(
      c,
      ~w(time_scale source_id contacts station_calendar requirements receipts) ++
        if(Map.has_key?(c, "service_blocking_asset_ids"),
          do: ["service_blocking_asset_ids"],
          else: []
        ),
      "command delivery"
    )

    case Map.fetch(c, "service_blocking_asset_ids") do
      {:ok, ids} ->
        unless is_list(ids) and length(ids) <= 1000 and length(Enum.uniq(ids)) == length(ids),
          do: raise(ArgumentError, "service blocking assets must be a list of unique IDs")

        Enum.each(ids, &Arguments.id!/1)

      :error ->
        :ok
    end

    unless S.supported_time_scale_label?(c["time_scale"]),
      do: raise(ArgumentError, "command time scale required")

    Arguments.id!(c["source_id"])

    for {key, max} <- [
          {"contacts", @max_contacts},
          {"station_calendar", @max_calendar},
          {"requirements", @max_requirements},
          {"receipts", @max_requirements}
        ] do
      unless is_list(c[key]) and length(c[key]) <= max,
        do: raise(ArgumentError, "bounded command #{key} required")
    end

    Enum.each(c["contacts"], fn x ->
      S.fields!(
        x,
        ~w(id type scenario_id ground_station_id starts_at_s ends_at_s source_window_id score),
        "declared command contact"
      )

      Enum.each(~w(id scenario_id ground_station_id source_window_id), &Arguments.id!(x[&1]))

      unless x["type"] == "command",
        do: raise(ArgumentError, "command contacts must have command type")

      a = Arguments.number!(x["starts_at_s"], "contact start", -1.0e12, 1.0e12)
      b = Arguments.number!(x["ends_at_s"], "contact end", -1.0e12, 1.0e12)
      unless b > a, do: raise(ArgumentError, "contact duration must be positive")
      Arguments.number!(x["score"], "contact priority", 0, 1.0e12)
    end)

    unique!(c["contacts"], "id")

    Enum.each(c["station_calendar"], fn x ->
      S.fields!(
        x,
        ~w(ground_station_id status starts_at_s ends_at_s),
        "declared station interval"
      )

      Arguments.id!(x["ground_station_id"])

      unless x["status"] in ~w(available unavailable maintenance),
        do: raise(ArgumentError, "unsupported station status")

      a = Arguments.number!(x["starts_at_s"], "station start", -1.0e12, 1.0e12)
      b = Arguments.number!(x["ends_at_s"], "station end", -1.0e12, 1.0e12)
      unless b > a, do: raise(ArgumentError, "station interval must be positive")
    end)

    Enum.each(c["requirements"], fn x ->
      S.fields!(
        x,
        ~w(request_id minimum_contact_duration_s lead_time_s deadline_s contact_ids),
        "command prerequisite"
      )

      Arguments.id!(x["request_id"])
      Arguments.positive!(x["minimum_contact_duration_s"], "command duration")
      Arguments.number!(x["lead_time_s"], "command lead time", 0, 1.0e9)
      Arguments.number!(x["deadline_s"], "command deadline", -1.0e12, 1.0e12)

      # An empty list is allowed: no declared contact can carry the command, so the request
      # cannot be served, and the evidence says so.
      unless is_list(x["contact_ids"]) and length(x["contact_ids"]) <= @max_contacts and
               length(Enum.uniq(x["contact_ids"])) == length(x["contact_ids"]) and
               Enum.all?(x["contact_ids"], fn id ->
                 Enum.any?(c["contacts"], &(&1["id"] == id))
               end),
             do: raise(ArgumentError, "prerequisite must name unique known contacts")
    end)

    # One contact may carry the commands for several prerequisites, as a real pass uplinks a
    # batch. Per-contact uplink capacity is not modelled.
    unique!(c["requirements"], "request_id")

    Enum.each(c["receipts"], &validate_receipt!/1)

    unless length(Enum.uniq_by(c["receipts"], &receipt_key/1)) == length(c["receipts"]),
      do: raise(ArgumentError, "duplicate command receipt for request and asset")

    c
  end

  def validate_receipt!(r) do
    S.fields!(
      r,
      ~w(request_id asset_id contact_id source_id delivered_at_s kind),
      "command receipt"
    )

    Enum.each(~w(request_id asset_id contact_id source_id), &Arguments.id!(r[&1]))
    Arguments.number!(r["delivered_at_s"], "command receipt time", -1.0e12, 1.0e12)

    unless r["kind"] in ~w(observed synthetic_prediction synthetic_execution),
      do: raise(ArgumentError, "explicit command receipt role required")

    r
  end

  @doc """
  Allocates the declared contacts. A contact is blocked by an unavailable or maintenance
  interval at its station. The rest are taken greedily by priority (highest score, then
  earliest start, then id); a contact is deferred only when it overlaps an already allocated
  contact at the same station or for the same spacecraft. Conflicts are pairwise, so a chain
  of overlaps (A and B share a spacecraft, B and C a station) still allocates A and C.
  Half-open intervals let adjacent contacts share a resource.
  """
  def allocation(c) do
    {blocked, open} =
      Enum.split_with(c["contacts"], fn x ->
        Enum.any?(
          c["station_calendar"],
          &(&1["ground_station_id"] == x["ground_station_id"] and
              &1["status"] in ~w(unavailable maintenance) and overlap?(&1, x))
        )
      end)

    {allocated, deferred} =
      open
      |> Enum.sort_by(&{-&1["score"], &1["starts_at_s"], &1["id"]})
      |> Enum.reduce({[], []}, fn x, {taken, put_off} ->
        case Enum.find(taken, &conflict?(&1, x)) do
          nil -> {[x | taken], put_off}
          y -> {taken, [{x, y["id"]} | put_off]}
        end
      end)

    allocated = Enum.sort_by(allocated, &{&1["starts_at_s"], &1["id"]})

    rows =
      (Enum.map(allocated, &row(&1, "allocated", "allocated", :null)) ++
         Enum.map(deferred, fn {x, by} -> row(x, "deferred", "capacity_conflict", by) end) ++
         Enum.map(blocked, &row(&1, "blocked", "station_unavailable", :null)))
      |> Enum.sort_by(&{&1["starts_at_s"], &1["contact_id"]})

    %{
      contacts: allocated,
      report: %{
        "contact_allocation" => %{
          "schema_contract" => "command_contact_allocation.v1",
          "model" => "pairwise_station_and_spacecraft_capacity_greedy_by_priority",
          "source" => c["source_id"],
          "rows" => rows,
          "allocated_count" => length(allocated),
          "deferred_count" => length(deferred),
          "blocked_count" => length(blocked)
        },
        "scope" => "declared_contact_feasibility_no_command_execution",
        "allocation_policy" => "allocate_declared_contacts_before_service_search"
      }
    }
  end

  defp row(x, status, reason, by),
    do:
      Map.take(x, ~w(scenario_id ground_station_id starts_at_s ends_at_s source_window_id type))
      |> Map.merge(%{
        "contact_id" => x["id"],
        "score" => x["score"],
        "allocation_status" => status,
        "effective_allocation_status" => status,
        "reason" => reason,
        "conflicting_contact_id" => by
      })

  defp conflict?(a, b),
    do:
      overlap?(a, b) and
        (a["ground_station_id"] == b["ground_station_id"] or a["scenario_id"] == b["scenario_id"])

  defp overlap?(a, b),
    do:
      Orbital.MissionAnalysis.Scheduling.Intervals.overlap?(
        a["starts_at_s"],
        a["ends_at_s"],
        b["starts_at_s"],
        b["ends_at_s"]
      )

  @doc "Spacecraft whose allocated contacts block service: all of them unless the config names some."
  def service_blocking?(c, asset_id),
    do: asset_id in Map.get(c, "service_blocking_asset_ids", [asset_id])

  @doc """
  When a command carried by `contact` is on board. Direct delivery only: the pass's own
  spacecraft, at the end of the pass. Relayed delivery (crosslinks) would change this and
  `eligible?/3` together.
  """
  def delivered_at(contact), do: contact["ends_at_s"]

  def apply(reports, nil, _, _, _), do: reports

  def apply(reports, c, assets, requests, attitude) do
    {boundary, scale} = boundary!(attitude, assets)
    unless c["time_scale"] == scale, do: raise(ArgumentError, "command time scale mismatch")
    ids = Enum.map(assets, & &1.id)

    unless Enum.all?(c["contacts"], &(&1["scenario_id"] in ids)),
      do: raise(ArgumentError, "command contact names unknown asset")

    rm = Map.new(requests, &{&1.id, &1})

    unless Enum.all?(c["requirements"], &Map.has_key?(rm, &1["request_id"])),
      do: raise(ArgumentError, "command prerequisite names inactive demand")

    a = allocation(c)
    receipts!(c, a, boundary)

    busy = %{
      "time_scale" => c["time_scale"],
      "outages" =>
        Enum.with_index(a.contacts, 1)
        |> Enum.filter(fn {contact, _} -> service_blocking?(c, contact["scenario_id"]) end)
        |> Enum.map(fn {contact, n} ->
          %{
            "id" => "command_contact_#{n}",
            "asset_id" => contact["scenario_id"],
            "starts_at_s" => contact["starts_at_s"],
            "ends_at_s" => contact["ends_at_s"],
            "scope" => %{"kind" => "all_activities"}
          }
        end)
    }

    reports =
      Orbital.MissionAnalysis.Scheduling.Availability.apply(
        reports,
        busy,
        assets,
        requests,
        attitude
      )

    Enum.map(reports, fn report ->
      req = Enum.find(c["requirements"], &(&1["request_id"] == report["request_id"]))

      if req do
        receipt =
          Enum.find(
            c["receipts"],
            &(&1["request_id"] == req["request_id"] and &1["asset_id"] == report["asset_id"])
          )

        contacts =
          Enum.filter(a.contacts, fn contact ->
            eligible?(contact, req, report["asset_id"]) and
              (contact["starts_at_s"] >= boundary or
                 (receipt && receipt["contact_id"] == contact["id"]))
          end)

        request = rm[report["request_id"]]

        contacts =
          if request.segment do
            Enum.filter(
              contacts,
              &(delivered_at(&1) + req["lead_time_s"] <= request.segment.starts_at_s)
            )
          else
            contacts
          end

        ready =
          contacts
          |> Enum.map(&(delivered_at(&1) + req["lead_time_s"]))
          |> Enum.min(fn -> nil end)

        original = report["opportunities"]

        clipped =
          if ready do
            Enum.flat_map(original, fn o ->
              start = max(o["starts_at_s"], ready)

              if start + rm[report["request_id"]].duration_s <= o["ends_at_s"],
                do: [Map.put(o, "starts_at_s", start)],
                else: []
            end)
          else
            []
          end

        report
        |> Map.put("opportunities", clipped)
        |> Map.put("command_delivery_evidence", %{
          "eligible_contact_ids" => Enum.map(contacts, & &1["id"]),
          "earliest_activity_start_s" => ready || :null,
          "receipt" => receipt || :null,
          "reason" =>
            if(ready, do: "eligible_declared_contact", else: "no_eligible_command_contact")
        })
        |> then(fn r ->
          if clipped == [] and original != [],
            do: Map.put(r, "status", "no_command_delivery_opportunity"),
            else: r
        end)
      else
        report
      end
    end)
  end

  # The planning boundary separates past contacts (which need receipts) from future ones. An
  # attitude study declares it; a sampled plan starts where its trajectories start.
  defp boundary!(%{horizon: %{start: start}}, _assets),
    do: {Orbital.Foundation.Epoch.to_seconds(start), Atom.to_string(start.scale)}

  defp boundary!(_attitude, [_ | _] = assets) do
    first =
      assets
      |> Enum.map(&Orbital.MissionAnalysis.Asset.Source.first_epoch/1)
      |> Enum.min_by(&Orbital.Foundation.Epoch.to_seconds(&1))

    {Orbital.Foundation.Epoch.to_seconds(first), Atom.to_string(first.scale)}
  end

  defp boundary!(_, _),
    do:
      raise(ArgumentError, "command delivery requires an explicit horizon or asset trajectories")

  def receipts!(c, a, boundary) do
    Enum.each(c["receipts"], fn receipt ->
      req = Enum.find(c["requirements"], &(&1["request_id"] == receipt["request_id"]))
      contact = Enum.find(a.contacts, &(&1["id"] == receipt["contact_id"]))

      unless (req && contact && receipt["asset_id"] == contact["scenario_id"]) and
               receipt["delivered_at_s"] == contact["ends_at_s"] and
               receipt["delivered_at_s"] <= boundary and
               eligible?(contact, req, receipt["asset_id"]),
             do:
               raise(
                 ArgumentError,
                 "command receipt does not match an eligible allocated contact before the boundary"
               )
    end)

    c
  end

  def eligible?(c, r, asset),
    do:
      c["scenario_id"] == asset and c["id"] in r["contact_ids"] and
        c["ends_at_s"] - c["starts_at_s"] >= r["minimum_contact_duration_s"] and
        c["ends_at_s"] <= r["deadline_s"]

  def synthetic_receipts(source, report, t, kind) do
    case source["study"]["scheduling"]["command_delivery"] do
      nil ->
        nil

      c ->
        a = allocation(c)
        old = Map.new(c["receipts"], &{receipt_key(&1), &1})

        Enum.reduce(report["activities"], old, fn act, acc ->
          req = Enum.find(c["requirements"], &(&1["request_id"] == act["request_id"]))

          if req && not Map.has_key?(acc, receipt_key(act)) do
            contact =
              Enum.filter(
                a.contacts,
                &(eligible?(&1, req, act["asset_id"]) and &1["ends_at_s"] <= t and
                    &1["ends_at_s"] + req["lead_time_s"] <= act["starts_at_s"])
              )
              |> Enum.sort_by(&{&1["ends_at_s"], &1["id"]})
              |> List.first()

            if contact,
              do:
                Map.put(acc, receipt_key(act), %{
                  "request_id" => act["request_id"],
                  "asset_id" => act["asset_id"],
                  "contact_id" => contact["id"],
                  "delivered_at_s" => contact["ends_at_s"],
                  "source_id" => "synthetic_declared_contact_execution",
                  "kind" => kind
                }),
              else: acc
          else
            acc
          end
        end)
        |> Map.values()
        |> Enum.sort_by(&receipt_key/1)
    end
  end

  defp unique!(xs, k),
    do:
      unless(length(Enum.uniq_by(xs, & &1[k])) == length(xs),
        do: raise(ArgumentError, "duplicate command #{k}")
      )

  defp receipt_key(row), do: {row["request_id"], row["asset_id"]}
end
