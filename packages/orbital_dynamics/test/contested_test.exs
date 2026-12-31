defmodule ContestedTest do
  use ExUnit.Case, async: false
  @root Path.expand("../../../examples", __DIR__)
  @mb 8_000_000

  defp subsets([]), do: [[]]

  defp subsets([head | tail]) do
    rest = subsets(tail)
    rest ++ Enum.map(rest, &[head | &1])
  end

  # Compare every pair, independent of the order the scheduler visits them.
  defp compatible?(windows) do
    for a <- windows, b <- windows, a["asset"] == b["asset"], a["id"] < b["id"] do
      gap = if a["site"] == b["site"], do: 0, else: 10
      a["end_s"] + gap <= b["start_s"] or b["end_s"] + gap <= a["start_s"]
    end
    |> Enum.all?()
  end

  defp enumerate(job) do
    for chosen <- subsets(job.windows), compatible?(chosen) do
      seconds = fn site ->
        Enum.sum(for w <- chosen, w["site"] == site, do: w["end_s"] - w["start_s"])
      end

      {2 * min(14, seconds.("red")) + min(10, seconds.("blue")),
       Enum.sort(Enum.map(chosen, & &1["id"]))}
    end
    |> Enum.max()
  end

  defp replay(job, r) do
    [stop, delivered, remaining, shortfall] = job.expected
    [start, _, _, release, turn] = job.grant
    [initial, capacity, request, bundle] = job.store
    assert initial <= capacity and request <= initial
    assert start >= release + turn

    expected =
      for i <- 0..(div(request, bundle) - 1),
          start + 2 * (i + 1) * bundle <= stop,
          do: {start + 2 * i * bundle, start + 2 * (i + 1) * bundle, bundle * @mb}

    actual =
      for flow <- r.delivery, b <- flow.bundles do
        assert [%{contact_id: "a", from: "leo_1", to: "equator_prime"} = hop] = b.hops
        assert b.arrival_s == hop.end_s
        {hop.start_s, hop.end_s, b.bits}
      end

    assert actual == expected
    assert Enum.sum_by(actual, &elem(&1, 2)) == delivered * @mb
    assert request - delivered == shortfall
    assert initial - delivered == remaining
    totals = r.ledger["spacecraft"]["leo_1"]["totals"]
    assert totals["backlog_bit"] == remaining * @mb
    assert totals["delivered_bit"] == delivered * @mb
    assert :ok == Orbital.DataStorage.replay(r.ledger)
    [projection] = r.repair["source_resource_projection_report"]["projected_resources"]
    assert projection["estimated_downlink_mb"] == delivered
    assert projection["projected_storage_used_mb"] == remaining
    assert projection["projected_downlink_margin"] == (500 - delivered) / 500
  end

  defp tournament(rows) do
    for {row, i} <- Enum.with_index(rows, 1) do
      ahead =
        Enum.count(rows, fn x ->
          x["candidate_diff_priority"] < row["candidate_diff_priority"] or
            (x["candidate_diff_priority"] == row["candidate_diff_priority"] and
               (x["candidate_score"] > row["candidate_score"] or
                  (x["candidate_score"] == row["candidate_score"] and
                     x["candidate_id"] < row["candidate_id"])))
        end)

      assert ahead + 1 == i
      assert row["rank"] == i
      assert row["selected"] == (i == 1)
    end
  end

  defp verify(job, r) do
    assert [%{"generation_index" => 1, "reason" => "below_minimum_bound"}] =
             r.search["rejected_moves"]

    assert r.search["selected_id"] == "local:priority:increase"
    assert r.search["selected_score"] == 50

    assert %{"score" => 55, "candidate_feasibility" => %{"eligible" => false}} =
             List.last(r.search["alternatives"])

    assert enumerate(job) == {36, job.ids}
    assert r.plan["selected"] == job.ids and r.plan["weighted_score"] == 36
    assert r.plan["credited_s"] == %{"red" => 14, "blue" => 8}
    assert r.plan["unmet_s"] == %{"red" => 0, "blue" => 2}
    [held, image | links] = r.repair["activities"]

    assert %{
             "id" => "held",
             "starts_at_s" => 10,
             "ends_at_s" => 75,
             "repair" => %{"reason" => "activity_locked_or_approved"}
           } = held

    assert image["id"] == "image"
    images = image["repair"]["replacement_ranking"]["rows"]
    blocked = Enum.find(r.proposals, &(&1["id"] == "blocked"))
    assert blocked["scenario_id"] == "leo_1" and held["scenario_id"] == "leo_2"

    assert blocked["starts_at_s"] < held["ends_at_s"] and
             held["starts_at_s"] < blocked["ends_at_s"]

    refute Enum.any?(images, &(&1["candidate_id"] == "blocked"))
    tournament(images)

    assert Enum.map(images, &{&1["candidate_id"], &1["ranking_score"]}) == [
             {"image", -91.5},
             {"z", -91.5}
           ]

    [stop, mb, _, short] = job.expected

    if mb > 0 do
      [link] = links
      assert link["id"] == "a"

      assert link["ends_at_s"] == stop and
               link["source_station_calendar_entry"]["ends_at_s"] == stop

      rows = link["repair"]["replacement_ranking"]["rows"]
      tournament(rows)

      assert Enum.map(rows, &{&1["candidate_id"], &1["ranking_score"]}) == [
               {"a", -93.0},
               {"high", 397.0}
             ]

      assert hd(rows)["link_capacity_pressure_shortfall_mb"] == short

      [[winner, _, _, _]] =
        subsets(job.bids)
        |> Enum.filter(fn rows ->
          Enum.sum_by(rows, fn [_, _, _, demand] -> String.to_float(demand) end) <= job.capacity
        end)
        |> Enum.max_by(&Enum.sum_by(&1, fn [_, _, n, _] -> String.to_integer(n) end))

      assert winner == link["id"]

      assert Enum.map(r.allocation["rows"], &{&1["contact_id"], &1["capacity_pack_status"]}) == [
               {"a", "selected_by_contention_resolution"},
               {"b", "deferred_by_reduced_station_capacity_pack"},
               {"c", "deferred_by_reduced_station_capacity_pack"}
             ]

      assert r.path.link_ids == ["a"]

      assert [%{id: "deadline", delivered_bits: 0}, %{id: "partial", completion_latency_s: nil}] =
               r.delivery

      assert Enum.map(r.checks, & &1["recommendation"]["recommended_branch_id"]) == [
               "alpha",
               :null
             ]

      for {check, eligible} <- Enum.zip(r.checks, [true, false]) do
        report = check["recommendation_eligibility"]

        assert report["eligible_ranked_branch_ids"] ==
                 if(eligible, do: ~w(alpha baseline), else: [])

        for row <- report["evaluations"] do
          assert row["eligible"] == eligible

          assert List.last(row["hard_feasibility"]["threshold_evaluations"])[
                   "supported_volume_mb"
                 ] == mb
        end
      end
    else
      assert links == [] and r.delivery == [] and r.allocation == nil

      assert Enum.any?(
               r.repair["deltas"],
               &(&1["reason"] == "missed_contact_no_viable_later_access_window")
             )
    end

    assert r.repair["approval_status"] == "operator_review_required"
    actions = Enum.map(r.repair["approval_requirements"], & &1["action"])

    assert actions ==
             if(mb > 0,
               do: ~w(approve_moved_contact approve_reassigned_observation),
               else: ~w(approve_reassigned_observation cancel)
             )

    terms = %{
      "activity_score" => 15.0,
      "link_capacity_pressure_penalty" => -1.0,
      "schedule_churn_penalty" => -200.0,
      "schedule_move_penalty" => -0.5
    }

    expected =
      if mb > 0 do
        Map.merge(terms, %{
          "activity_score" => 25.0,
          "candidate_diff_pressure_penalty" => -1.0,
          "station_calendar_pressure_penalty" => -1.0,
          "schedule_move_penalty" => -1.5
        })
      else
        terms
      end

    assert r.repair["score_terms"] == expected
    assert_in_delta r.repair["score"], Enum.sum(Map.values(expected)), 1.0e-9
    assert length(r.strategy["branches"]) == 2

    for b <- r.strategy["branches"] do
      t = b["score_terms"]
      assert t["resource_score"] == 7.5
      assert t["coverage_score"] == 5
      assert t["fuel_preservation_score"] == 1
      assert t["asset_balance_score"] == 1
      assert t["mission_value_score"] == if(mb > 0, do: 40, else: 20)
      assert t["latency_penalty"] == if(mb > 0, do: -15, else: 0)
      assert t["downlink_completion_score"] == if(mb > 0, do: 10, else: 0)
      assert t["expected_score"] == if(mb > 0, do: 49.5, else: 34.5)
    end

    assert {:ok, _} = Orbital.Artifact.Catalog.validate(r.repair)
    replay(job, r)
  end

  test "enumerated calendar matches accepted work and chronological service" do
    jobs = Contested.inputs(@root)
    results = Enum.map(jobs, &Contested.run/1)
    Enum.zip_with(jobs, results, &verify/2)
    assert length(Enum.uniq_by(results, & &1.repair["repair_metadata"]["repair_id"])) == 3
  end

  test "independent checks reject moved or repeated bookings, swapped ties and artifact tampering" do
    job = Enum.at(Contested.inputs(@root), 1)
    r = Contested.run(job)

    assert_raise ArgumentError, "inadmissible recorder request", fn ->
      Contested.run(%{job | store: [59, 1000, 60, 15]})
    end

    moved =
      put_in(
        r,
        [:delivery, Access.at(1), :bundles, Access.at(0), :hops, Access.at(0), :start_s],
        151
      )

    duplicate = update_in(r, [:delivery, Access.at(1), :bundles], &(&1 ++ &1))

    for bad <- [moved, duplicate],
        do: assert_raise(ExUnit.AssertionError, fn -> replay(job, bad) end)

    rows = Enum.at(r.repair["activities"], 1)["repair"]["replacement_ranking"]["rows"]
    assert_raise ExUnit.AssertionError, fn -> tournament(Enum.reverse(rows)) end

    tampered =
      put_in(
        r.repair,
        ["activities", Access.at(2), "repair", "candidate_diff", "invalidated_reason"],
        "stale"
      )

    assert {:error, errors} = Orbital.Artifact.Catalog.validate(tampered)
    assert Enum.any?(errors["errors"], &(&1["path"] == "$.activities[2].repair.candidate_diff"))
  end

  test "stale score bindings block both branches before volume failures" do
    job = Enum.find(Contested.inputs(@root), &(&1.name == "shortened"))
    [fresh, _] = Contested.run(job).checks
    assert fresh["recommendation"]["recommended_branch_id"] == "alpha"
    mismatch = "parameter_content_identity_registry_mismatch"
    [low, high] = Contested.run(job, stale: true).checks

    for {check, reasons} <- [{low, [mismatch]}, {high, [mismatch, "downlink_threshold_not_met"]}] do
      assert check["recommendation"]["recommended_branch_id"] == :null
      report = check["recommendation_eligibility"]
      assert report["eligible_ranked_branch_ids"] == []
      assert length(report["evaluations"]) == 2

      for row <- report["evaluations"] do
        assert row["hard_feasibility"]["blocker_reasons"] == reasons

        assert List.last(row["hard_feasibility"]["threshold_evaluations"])["supported_volume_mb"] ==
                 15
      end
    end
  end

  alias Contested.Worker
  @tag :integration
  test "supervised replay retains subsequent results across explicit survivor retry" do
    unless Node.alive?() do
      {_, 0} = System.cmd("epmd", ["-daemon"])
      {:ok, _} = Node.start(:"schedule_#{System.pid()}@127.0.0.1", :longnames)
      on_exit(fn -> Node.stop() end)
    end

    [original, cut, withdrawn] = jobs = Contested.inputs(@root)
    build = Worker.identity()
    {peer, a} = peer(build)
    {_, b} = peer(build)
    assert node(a) != node(b)
    local = Enum.with_index(jobs, fn j, i -> Worker.run(i, j, nil) end)
    expected = Worker.assemble(jobs, local)
    Enum.zip_with(jobs, expected, &verify/2)

    for bad <- [
          tl(local),
          local ++ [hd(local)],
          List.update_at(local, 0, &put_elem(&1, 1, "wrong"))
        ] do
      assert_raise ArgumentError, fn -> Worker.assemble(jobs, bad) end
    end

    for {first, next} <- [{a, b}, {b, a}] do
      earlier = submit(first, 0, original, self())
      assert_receive {:ready, pid, hash}, 10000
      assert hash == Worker.digest(hd(expected))
      later = Task.await(submit(next, 1, cut, nil), 10000)
      send(pid, :deliver)

      results = [
        later,
        Task.await(earlier, 10000),
        Task.await(submit(first, 2, withdrawn, nil), 10000)
      ]

      assert Worker.assemble(jobs, results) === expected

      IO.inspect({node(first), Enum.map(results, &{elem(&1, 3), elem(&1, 4)})},
        label: "worker us and VM bytes"
      )
    end

    lost = submit(a, 1, cut, self())
    assert_receive {:ready, _, hash}, 10000
    assert hash == Worker.digest(Enum.at(expected, 1))

    saved = [
      Task.await(submit(b, 0, original, nil), 10000),
      Task.await(submit(b, 2, withdrawn, nil), 10000)
    ]

    assert_raise ArgumentError, fn -> Worker.assemble(jobs, saved) end
    :ok = :peer.stop(peer)
    ref = lost.ref
    assert_receive {:DOWN, ^ref, :process, _, reason}, 10000
    assert reason in [:noconnection, :shutdown, :killed]
    refute_received {^ref, _}
    recovered = Task.await(submit(b, 1, cut, nil), 10000)
    assert Worker.assemble(jobs, [recovered | saved]) === expected
    assert_raise ArgumentError, fn -> Worker.assemble(jobs, [recovered, recovered | saved]) end

    IO.inspect(
      {Enum.map(local, &elem(&1, 3)), :erlang.memory(:total), :erlang.external_size(jobs),
       :erlang.external_size(expected)},
      label: "local us, VM, input and result bytes"
    )
  end

  defp submit(pid, i, input, barrier),
    do: Task.Supervisor.async_nolink(pid, Worker, :run, [i, input, barrier])

  defp peer(build) do
    {:ok, pid, target} =
      :peer.start(%{
        name: :peer.random_name(),
        host: ~c"127.0.0.1",
        longnames: true,
        connection: :standard_io,
        args: [~c"+S", ~c"2:2", ~c"-setcookie", Atom.to_charlist(Node.get_cookie())]
      })

    on_exit(fn -> if Process.alive?(pid), do: :peer.stop(pid) end)
    :ok = :erpc.call(target, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :erpc.call(target, Application, :ensure_all_started, [:orbital_dynamics])
    ^build = :erpc.call(target, Worker, :identity, [])
    {pid, :erpc.call(target, MissionReplay.Worker, :start, [])}
  end
end
