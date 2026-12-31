defmodule Contested do
  @moduledoc false
  @behaviour Orbital.Optimization.LocalSearch.Feasibility
  alias Orbital.MissionAnalysis.Scheduling.SharedDemand
  alias Orbital.Contacts.{ContactPlanning.ContactAllocation, Network}
  alias Orbital.Campaign.Planner.LocalSearchSupport
  alias Orbital.CampaignEvidence.SourceEvidenceRegistry, as: Registry
  alias Contested.Repair
  @mb 8_000_000

  # Each left anchor owns the next minute. Map the SI clock through the
  # original ten-second TDB edges, including the sub-microsecond offset.
  defp environment(root) do
    read = fn name ->
      Path.join(root, "propagation_replay_consumer/src/#{name}.820497600")
      |> File.stream!()
      |> Enum.map(fn line ->
        String.split(line, [",", " ", "\n"], trim: true) |> Enum.map(&elem(Float.parse(&1), 0))
      end)
    end

    frames = read.("frames")
    resources = read.("resources")
    [at, _, _, wh, _] = Enum.at(resources, 119)
    true = abs(at - 1200) < 1.0e-6 and wh > 20
    237 = Enum.find_index(resources, &(Enum.at(&1, 3) < 20))

    visible = fn local ->
      i = div(Enum.count(resources, &(hd(&1) <= 1501 + local)), 6)
      [x, y, z | _] = Enum.at(frames, i)
      radius = :math.sqrt(x * x + y * y + z * z)

      Enum.all?([0.0, 0.01, -0.01], fn angle ->
        projected = x * :math.cos(angle) - y * :math.sin(angle)
        projected >= x - 0.011 * radius and projected > 6378.137
      end)
    end

    false = visible.(900)
    %{wh: wh, visible: Enum.filter(0..300, visible)}
  end

  def inputs(root) do
    environment = environment(root)

    data =
      File.stream!(Path.join(root, "contested_schedule_consumer/src/calendar.txt"))
      |> Stream.reject(&String.starts_with?(&1, "#"))
      |> Enum.map(&String.split/1)
      |> Enum.group_by(&hd/1, &tl/1)

    [[capacity]] = data["capacity"]
    [grant] = data["grant"]
    [store] = data["store"]
    [prior] = data["prior"]

    windows =
      for [id, asset, site, a, b] <- data["visit"],
          do: %{
            "id" => id,
            "asset" => asset,
            "site" => site,
            "start_s" => String.to_integer(a),
            "end_s" => String.to_integer(b)
          }

    for [name | values] <- data["case"] do
      %{
        name: name,
        environment: environment,
        prior: Enum.map(prior, &String.to_integer/1),
        expected: Enum.map(values, &String.to_integer/1),
        ids: hd(data["expect"]),
        windows: windows,
        grant: Enum.map(grant, &String.to_integer/1),
        store: Enum.map(store, &String.to_integer/1),
        capacity: String.to_float(capacity),
        bids: data["bid"]
      }
    end
  end

  def prepare(limit, _), do: limit
  def evaluate(a, limit), do: %{"eligible" => 15 * a["parameters"]["slots"] <= limit}
  def mode, do: "station"
  def assumptions(_), do: %{}
  def result_fields(_, _, _, _), do: %{}
  def model_limits(limits), do: ["fixed_slot_length" | limits]

  def run(job, opts \\ []) do
    [start, full, cut, release, turn] = job.grant
    true = release + turn <= start

    search =
      Orbital.Optimization.LocalSearch.explainable(
        %{priority: 1, slots: 2},
        fn p -> %{value: 10 * p["priority"], service: 15 * p["slots"]} end,
        steps: %{priority: 1, slots: 1},
        bounds: %{priority: {1, 2}, slots: {1, 3}},
        feasibility: {__MODULE__, cut - start}
      )

    winner = Enum.find(search["alternatives"], &(&1["id"] == search["selected_id"]))

    stop =
      case job.name do
        "original" -> full
        "shortened" -> start + 15 * winner["parameters"]["slots"]
        "withdrawn" -> start
      end

    sites = %{
      "red" => %{"demand_s" => 14, "priority" => winner["parameters"]["priority"]},
      "blue" => %{"demand_s" => 10, "priority" => 1}
    }

    plan = SharedDemand.plan!(job.windows, sites, 10)
    selected = Enum.filter(job.windows, &(&1["id"] in plan["selected"]))
    ^plan = SharedDemand.summary(selected, sites)
    image = Enum.find(selected, &(&1["id"] == "image"))
    true = Enum.all?(start..stop, &(&1 in job.environment.visible))
    {station, allocation} = allocate(job.bids, start, stop, job.capacity)
    {repair, proposals} = Repair.run(start, stop, image, job.store, job.prior, job.capacity)
    [_held | accepted] = repair["activities"]
    request = Repair.strategy_request(Enum.map(accepted, &Map.delete(&1, "repair")), stop)
    strategy = Orbital.Replanning.strategy(request)
    link = Enum.find(accepted, &(&1["type"] == "downlink"))
    true = station == (link && link["id"])
    {path, delivery} = book(link, job.store)
    ledger = ledger(delivery, job.store)

    checks =
      if link,
        do: thresholds(start, stop, job, request, strategy["branches"], opts),
        else: []

    %{
      name: job.name,
      search: search,
      plan: plan,
      allocation: allocation,
      proposals: proposals,
      repair: repair,
      strategy: strategy,
      path: path,
      delivery: delivery,
      ledger: ledger,
      checks: checks
    }
  end

  defp allocate(_, start, start, _), do: {nil, nil}

  defp allocate(bids, start, stop, capacity) do
    contacts =
      for [id, sat, score, demand] <- bids do
        %{
          "id" => id,
          "type" => "downlink",
          "scenario_id" => sat,
          "spacecraft_id" => sat,
          "direction" => "downlink",
          "ground_station_id" => "equator_prime",
          "starts_at_s" => start,
          "ends_at_s" => stop,
          "score" => String.to_integer(score),
          "required_capacity_fraction" => String.to_float(demand)
        }
      end

    {[contact], report} =
      ContactAllocation.allocate_contacts(contacts, Repair.provider(start, stop, capacity),
        policy: %{selection_rule: "highest_score_earliest_start"}
      )

    {contact["id"], report}
  end

  defp book(nil, _), do: {nil, []}

  defp book(link, [initial, capacity, request, bundle]) do
    unless request > 0 and request <= initial and initial <= capacity,
      do: raise(ArgumentError, "inadmissible recorder request")

    a = link["starts_at_s"]
    b = link["ends_at_s"]
    src = link["scenario_id"]
    dest = link["ground_station_id"]
    rf = Network.link(link["id"], src, dest, :rf, [{a, b, @mb / 2, 0}])
    plan = Network.assign([rf], %{src => %{rf: 1}, dest => %{rf: 1}})

    flows =
      for {id, p, d} <- [{"partial", 1, b}, {"deadline", 2, a + 29}],
          do: %{
            id: id,
            source: src,
            destinations: [dest],
            release_s: a,
            priority: p,
            bits: request * @mb,
            bundle_bits: bundle * @mb,
            deadline_s: d
          }

    {Network.path(plan, a, src, [dest]), Network.deliver(plan, flows)}
  end

  defp ledger(delivery, [initial, capacity, _, _]) do
    offers =
      for flow <- delivery, b <- flow.bundles, h <- b.hops do
        %{
          "kind" => "offer",
          "contact_id" => h.contact_id,
          "timing" => "interval",
          "starts_at_s" => h.start_s,
          "ends_at_s" => h.end_s,
          "amount" => @mb / 2,
          "playback_cap" => @mb / 2,
          "evidence" => flow.id
        }
      end

    contacts =
      if offers == [],
        do: [],
        else: [
          %{"contact_id" => "a", "capacity_kind" => "pass_capacity", "capacity_id" => "grant"}
        ]

    asset = %{
      "starts_at_s" => 0.0,
      "ends_at_s" => 300.0,
      "capacity_bit" => capacity * @mb,
      "coverage" => "supported",
      "initial_lots" => [%{"volume_bit" => initial * @mb, "generated_at_s" => 0.0}],
      "contacts" => contacts,
      "ledger" => offers
    }

    Orbital.DataStorage.budget(%{"leo_1" => asset})
  end

  defp thresholds(start, stop, job, request, branches, opts) do
    [initial, capacity, volume, _] = job.store

    params =
      LocalSearchSupport.downlink_parameters("station-r1")
      |> put_in([:rf_link, :occupied_bandwidth, :value], 8.0e6)
      |> put_in([:geometry, :sample_at, :value], (start + stop) / 2)
      |> put_in([:spacecraft_terminal, :transmit_power, :value], 200.0)
      |> put_in([:spacecraft_terminal, :spacecraft_id], "leo_1")
      |> put_in([:ground_terminal, :ground_station_id], "equator_prime")
      |> put_in([:access_window, :spacecraft_id], "leo_1")
      |> put_in([:access_window, :ground_station_id], "equator_prime")

    link =
      Orbital.Link.DownlinkLinkBudget.build(
        %{
          id: "a",
          type: "downlink",
          spacecraft_id: "leo_1",
          ground_station_id: "equator_prime",
          direction: "downlink",
          mode: "fixed_single_carrier",
          starts_at_s: start,
          ends_at_s: stop,
          source_window_id: "access_1",
          source_window_revision: "window-r7"
        },
        params
      )

    trace =
      Orbital.Resources.ResourceStateTrace.trace(
        [],
        %{
          LocalSearchSupport.initial_resource_summary()
          | battery_energy_used_wh: 100.0 - job.environment.wh,
            storage_capacity_mb: capacity * 1.0,
            storage_used_mb: initial * 1.0,
            spacecraft_id: "leo_1"
        },
        provenance: %{resource_state_trace_revision: "station-r1"}
      )

    entries =
      Map.new(branches, fn b ->
        terms = b["score_terms"]
        evidence = if opts[:stale], do: Map.put(terms, "expected_score", -1.0), else: terms
        Registry.entry(b["branch_id"], "station-r1", evidence, trace["id"], link["id"])
      end)

    registry = Registry.build(entries)

    for floor <- [0.25, 1.0] do
      threshold = %{
        "operator" => "greater_than_or_equal",
        "metric" => "completion_fraction",
        "threshold" => floor,
        "required_volume_mb" => volume * 1.0
      }

      charge = %{
        "operator" => "greater_than_or_equal",
        "metric" => "minimum_battery_state_of_charge",
        "threshold" => 0.2
      }

      candidates =
        for b <- branches,
            do: %{
              "alternative_id" => b["branch_id"],
              "resource_state_trace" => trace,
              "resource_threshold" => charge,
              "downlink_link_budget" => link,
              "downlink_threshold" => threshold
            }

      config = %{"mode" => "hard", "candidates" => candidates, "evidence_registry" => registry}
      Orbital.Replanning.strategy(Map.put(request, :recommendation_eligibility, config))
    end
  end
end
