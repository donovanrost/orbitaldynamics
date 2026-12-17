defmodule Orbital.MissionAnalysis.VerifiedRouteTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Scheduling.{VerifiedRoute, SharedDemand, StaticEvaluator}
  alias Orbital.MissionAnalysis.Scheduling

  test "per-asset labels agree with exhaustive subsets on small resource-capped instances" do
    for seed <- 1..24 do
      sites = %{
        "a" => %{"demand_s" => 3, "priority" => 1},
        "b" => %{"demand_s" => 4, "priority" => 2}
      }

      slots =
        for i <- 0..5 do
          start = rem(i * 5 + seed * i * i, 12)

          %{
            id: "window-#{i}",
            site: if(rem(i + seed, 3) == 0, do: "a", else: "b"),
            start: start,
            stop: start + 1 + rem(i + seed, 3),
            request: %{resource_costs: %{"tokens" => 1}}
          }
        end

      all = Enum.reduce(slots, [[]], fn s, subsets -> subsets ++ Enum.map(subsets, &[s | &1]) end)

      optimal =
        for path <- all,
            length(path) <= 2,
            path
            |> Enum.sort_by(& &1.start)
            |> Enum.chunk_every(2, 1, :discard)
            |> Enum.all?(fn [a, b] ->
              a.stop + if(a.site == b.site, do: 0, else: 1) <= b.start
            end),
            do: score(path, sites)

      {chosen, _} =
        VerifiedRoute.select(slots, sites, %{"tokens" => 2}, 0, 1, MapSet.new(), fn _, _ ->
          true
        end)

      assert score(chosen, sites) == Enum.max(optimal)
    end
  end

  test "matched contested routes quantify the gap from ordering assets" do
    specs = %{
      "red" => %{"demand_s" => 4, "priority" => 2},
      "blue" => %{"demand_s" => 4, "priority" => 1}
    }

    rows =
      for {asset, site} <- [{"a", "red"}, {"a", "blue"}, {"b", "red"}] do
        %{"asset" => asset, "site" => site, "id" => asset <> site, "start_s" => 0, "end_s" => 4}
      end

    assert SharedDemand.plan!(rows, specs, 1)["weighted_score"] == 12

    {total, _} =
      Enum.reduce(["a", "b"], {0, specs}, fn id, {score, ledger} ->
        slots =
          for r <- rows,
              r["asset"] == id,
              do: %{
                id: r["id"],
                site: r["site"],
                start: 0,
                stop: 4,
                request: %{resource_costs: %{}}
              }

        {booked, _} =
          VerifiedRoute.select(slots, ledger, %{}, 0, 1, MapSet.new(), fn _, _ -> true end)

        {score + score(booked, ledger),
         Enum.reduce(booked, ledger, fn w, s -> put_in(s, [w.site, "demand_s"], 0) end)}
      end)

    assert total == 8

    requests =
      for {id, s} <- specs,
          do: %{
            id: id,
            value: s["priority"],
            duration_s: 4,
            resource_costs: %{},
            activity_type: "service"
          }

    assets = for id <- ["a", "b"], do: %{id: id, resource_budgets: %{}}

    opportunities =
      for r <- rows,
          do: %{
            "id" => r["id"],
            "asset_id" => r["asset"],
            "request_id" => r["site"],
            "starts_at_s" => 0,
            "ends_at_s" => 4
          }

    {:ok, selected, _, _, _, _} =
      Scheduling.run(
        opportunities,
        requests,
        &StaticEvaluator.evaluate(assets, requests, &1, 0),
        nil
      )

    assert score(
             Enum.map(
               selected,
               &%{site: &1["request_id"], start: &1["starts_at_s"], stop: &1["ends_at_s"]}
             ),
             specs
           ) == 8
  end

  test "generated contested fleets compare ordered routes and greedy bookings with exhaustive subsets" do
    sites = %{
      "a" => %{"demand_s" => 4, "priority" => 3},
      "b" => %{"demand_s" => 6, "priority" => 2},
      "c" => %{"demand_s" => 3, "priority" => 1}
    }

    requests =
      for {id, spec} <- sites,
          do: %{
            id: id,
            duration_s: 2,
            value: spec["priority"],
            activity_type: "service",
            resource_costs: %{}
          }

    scores =
      for seed <- 1..18 do
        assets = for i <- 0..(1 + rem(seed, 3)), do: %{id: "asset-#{i}", resource_budgets: %{}}

        slots =
          for {asset, i} <- Enum.with_index(assets), j <- 0..2 do
            t = rem(i * 23 + j * 7 + seed * (i + 1) * (j + 3), 8)
            site = Enum.at(["a", "b", "c"], rem(seed * (j + 1) + i + j * j, 3))

            %{
              asset: asset.id,
              id: "slot-#{i}-#{j}",
              site: site,
              start: t,
              stop: t + 2,
              request: %{resource_costs: %{}}
            }
          end

        subsets = Enum.reduce(slots, [[]], fn s, sets -> sets ++ Enum.map(sets, &[s | &1]) end)

        optimum =
          subsets
          |> Enum.filter(fn chosen ->
            Enum.all?(Enum.group_by(chosen, & &1.asset), fn {_, path} ->
              path
              |> Enum.sort_by(& &1.start)
              |> Enum.chunk_every(2, 1, :discard)
              |> Enum.all?(fn [a, b] -> a.stop <= b.start end)
            end)
          end)
          |> Enum.map(&score(&1, sites))
          |> Enum.max()

        rows =
          for s <- slots,
              do: %{
                "asset" => s.asset,
                "id" => s.id,
                "site" => s.site,
                "start_s" => s.start,
                "end_s" => s.stop
              }

        assert SharedDemand.plan!(rows, sites, 0)["weighted_score"] == optimum

        {ordered, _} =
          Enum.reduce(assets, {[], sites}, fn asset, {selected, ledger} ->
            {path, _} =
              VerifiedRoute.select(
                Enum.filter(slots, &(&1.asset == asset.id)),
                ledger,
                %{},
                0,
                0,
                MapSet.new(),
                fn _, _ -> true end
              )

            fresh =
              Enum.reduce(path, ledger, fn s, caps ->
                update_in(caps, [s.site, "demand_s"], &max(0, &1 - 2))
              end)

            {path ++ selected, fresh}
          end)

        windows =
          for s <- slots,
              do: %{
                "id" => s.id,
                "asset_id" => s.asset,
                "request_id" => s.site,
                "starts_at_s" => s.start,
                "ends_at_s" => s.stop
              }

        {:ok, greedy, _, _, _, _} =
          Scheduling.run(
            windows,
            requests,
            &StaticEvaluator.evaluate(assets, requests, &1, 0),
            nil
          )

        selected = MapSet.new(greedy, & &1["opportunity_id"])

        {optimum, score(ordered, sites),
         score(Enum.filter(slots, &MapSet.member?(selected, &1.id)), sites)}
      end

    totals = Enum.reduce(scores, {0, 0, 0}, fn {o, b, g}, {x, y, z} -> {x + o, y + b, z + g} end)
    assert Enum.all?(scores, fn {o, b, g} -> b <= o and g <= o end)
    assert totals == {422, 410, 216}
  end

  defp run_fleet(
         ids,
         demand,
         evaluate,
         project \\ fn _, _ -> fn -> {nil, nil, nil} end end,
         separate \\ []
       ) do
    alias Orbital.MissionAnalysis.Admission
    alias Orbital.MissionAnalysis.Scheduling.VerifiedFleet
    assets = for id <- ids, do: %{id: id}
    requests = [%{id: "r", subject: %{id: "site"}}]

    requests =
      if separate == [], do: requests, else: [%{id: "other", subject: %{id: "other"}} | requests]

    wave =
      for {asset, i} <- Enum.with_index(assets) do
        window = %{
          "id" => asset.id,
          "request_id" => if(asset.id in separate, do: "other", else: "r")
        }

        {true, i, [%{"opportunities" => [window]}], %{}, 100, 1}
      end

    policy = %{
      assets: %{},
      resources: nil,
      path_constraints: nil,
      horizon: %{terminals: %{}},
      max_evaluations: 50
    }

    sites = Map.new(requests, &{&1.subject.id, %{"demand_s" => demand, "priority" => 1}})
    opts = %{sites: sites, site_change_s: 0}

    budget = %Admission{
      workers: length(ids),
      batch_work: 1000,
      result_bytes: 100_000,
      retained_bytes: 100_000,
      spool_bytes: 100_000,
      opportunity_spool_bytes: 100_000,
      output_bytes: 100_000,
      replay_evaluations: 50
    }

    VerifiedFleet.run(
      wave,
      assets,
      requests,
      %{state_at: nil, reference_screen: nil, limb_lookup: nil},
      project,
      policy,
      nil,
      opts,
      budget,
      [node()],
      evaluate
    )
  end

  test "a debit signals only active proposals that read the changed site" do
    parent = self()

    evaluate = fn asset, [window], _, _, _, shared ->
      Orbital.MissionAnalysis.Budget.charge!("attitude")

      cond do
        shared.audit_bookings ->
          assert shared.obsolete == nil
          send(parent, :debited)
          {:ok, shared.audit_bookings, [], %{}, %{}, %{}}

        asset.id == "first" ->
          send(parent, {:head, self()})
          assert_receive :commit, 5000

          a = %{
            "asset_id" => asset.id,
            "id" => asset.id,
            "opportunity_id" => window["id"],
            "request_id" => "r",
            "starts_at_s" => 0,
            "ends_at_s" => 4
          }

          {:ok, [a], [], %{}, %{}, %{audit_required: true}}

        shared.obsolete ->
          send(parent, {asset.id, self(), shared.obsolete})
          assert_receive :resume, 5000

          if :atomics.get(shared.obsolete, 1) == 1,
            do: {:obsolete, :completed_proofs, %{"verification" => 1, "aborted_attempts" => 1}},
            else: {:ok, [], [], %{}, %{}, %{}}

        true ->
          assert shared.route_proofs == :completed_proofs
          assert shared.sites["site"]["demand_s"] == 0
          {:ok, [], [], %{}, %{}, %{}}
      end
    end

    project = fn _, _ -> fn -> {nil, nil, nil} end end

    task =
      Task.async(fn ->
        run_fleet(~w(first affected unaffected), 4, evaluate, project, ["unaffected"])
      end)

    assert_receive {:head, head}, 5000
    assert_receive {"affected", a, changed}, 5000
    assert_receive {"unaffected", b, unchanged}, 5000
    send(head, :commit)
    assert_receive :debited, 5000
    assert :atomics.get(changed, 1) == 1
    assert :atomics.get(unchanged, 1) == 0
    send(a, :resume)
    send(b, :resume)
    assert {:bounded_schedule, _, times} = Task.await(task)
    assert times["replay_callbacks"]["attitude"] == 5
    assert times["discarded_proposals"] == 1
    assert times["committed_attempt_timings_ms"]["speculative_aborted_attempts"] == 1
  end

  test "validated debits feed successors while independent audits finish out of order" do
    parent = self()

    for outcome <- [:ok, :mismatch, :fail_both, :lost] do
      attempts = :atomics.new(1, [])

      evaluate = fn asset, [window], _, _, _, shared ->
        Orbital.MissionAnalysis.Budget.charge!("attitude")
        id = asset.id

        if bookings = shared.audit_bookings do
          assert [%{"opportunity_id" => ^id}] = bookings

          if id == "first" do
            if outcome == :lost and :atomics.add_get(attempts, 1, 1) == 1,
              do: Process.exit(self(), :kill)

            send(parent, {:first_audit, self()})

            receive do
              :release -> :ok
            after
              5000 -> raise "successor audit did not run"
            end
          else
            send(parent, :second_audit)
          end

          case outcome do
            :fail_both ->
              {:error, {:failed_audit, id}}

            :mismatch when id == "first" ->
              {:ok, [Map.put(hd(bookings), "ends_at_s", 5)], [], %{}, %{}, %{}}

            _ ->
              {:ok, bookings, [], %{}, %{"physical_sha256" => "checked-" <> id}, %{}}
          end
        else
          remaining = shared.sites["site"]["demand_s"]

          a = %{
            "asset_id" => id,
            "id" => id,
            "opportunity_id" => window["id"],
            "request_id" => "r",
            "starts_at_s" => 0,
            "ends_at_s" => 4
          }

          {:ok, [a], [], %{}, %{}, %{:audit_required => true, "balance" => remaining}}
        end
      end

      task = Task.async(fn -> run_fleet(~w(first second), 8, evaluate) end)
      assert_receive {:first_audit, first}, 5000
      assert_receive :second_audit, 5000
      send(first, :release)

      case outcome do
        :fail_both ->
          assert {:error, {:failed_audit, "first"}} = Task.await(task)

        :mismatch ->
          assert {:error, {:audit_debit_mismatch, "first"}} = Task.await(task)

        _ ->
          assert {:bounded_schedule, report, times} = Task.await(task)
          assert Enum.map(report["assets"], & &1["balance"]) == [8, 4]

          assert Enum.map(report["assets"], & &1["physical_sha256"]) ==
                   ~w(checked-first checked-second)

          assert times["audit_count"] == 2
          assert times["peak_audit_backlog"] == 2
          assert times["worker_loss_retries"] == if(outcome == :lost, do: 1, else: 0)

          assert times["replay_callbacks"]["attitude"] ==
                   4 + times["stale_retries"] + times["worker_loss_retries"]

          assert times["useful_worker_occupancy"] <= times["scheduling_worker_occupancy"]
      end
    end
  end

  test "earlier audits take precedence over proposal failures in either completion order" do
    parent = self()

    for failure <- [:error, :raise, :exit],
        order <- [:audit_first, :proposal_first, :audit_passes] do
      evaluate = fn asset, [window], _, _, _, shared ->
        case {asset.id, shared.audit_bookings} do
          {"first", nil} ->
            booking = %{
              "asset_id" => asset.id,
              "id" => asset.id,
              "opportunity_id" => window["id"],
              "request_id" => "r",
              "starts_at_s" => 0,
              "ends_at_s" => 4
            }

            {:ok, [booking], [], %{}, %{}, %{audit_required: true}}

          {"first", bookings} ->
            send(parent, {:audit, self()})

            receive do
              :release -> :ok
            after
              5000 -> raise "audit release timed out"
            end

            if order == :audit_passes,
              do: {:ok, bookings, [], %{}, %{}, %{}},
              else: {:error, :earlier_audit}

          {"second", nil} ->
            if shared.sites["site"]["demand_s"] == 8 do
              {:ok, [], [], %{}, %{}, %{}}
            else
              send(parent, {:proposal, self()})

              receive do
                :release -> :ok
              after
                5000 -> raise "proposal release timed out"
              end

              case failure do
                :error -> {:error, :later_proposal}
                :raise -> raise ArgumentError, "later proposal"
                :exit -> Process.exit(self(), :kill)
              end
            end
        end
      end

      task =
        Task.async(fn ->
          try do
            run_fleet(~w(first second), 8, evaluate)
          rescue
            e in ArgumentError -> {:raised, e.message}
          end
        end)

      assert_receive {:audit, audit}, 5000
      assert_receive {:proposal, proposal}, 5000

      if order != :audit_first do
        send(proposal, :release)

        if failure == :exit do
          assert_receive {:proposal, retry}, 5000
          send(retry, :release)
        end

        assert Task.yield(task, 25) == nil
      end

      send(audit, :release)
      result = Task.await(task)

      case {order, failure} do
        {:audit_passes, :error} ->
          assert result == {:error, :later_proposal}

        {:audit_passes, :raise} ->
          assert result == {:raised, "later proposal"}

        {:audit_passes, :exit} ->
          assert result == {:error, {:scheduling_worker_failed, "second", :killed}}

        _ ->
          assert result == {:error, :earlier_audit}
      end
    end
  end

  test "a delayed first worker and a lost second worker commit the same ledger exactly once" do
    alias Orbital.MissionAnalysis.Budget

    run = fn fault ->
      attempts = :atomics.new(1, [])

      evaluate = fn asset, [window], _, _, _, shared ->
        Budget.charge!("attitude")

        if fault do
          case asset.id do
            "first" ->
              Process.sleep(30)

            "second" ->
              if (fault == :proposal or shared.sites["site"]["demand_s"] == 0) and
                   :atomics.add_get(attempts, 1, 1) == 1,
                 do: Process.exit(self(), :kill)
          end
        end

        a = %{
          "asset_id" => asset.id,
          "id" => asset.id,
          "opportunity_id" => window["id"],
          "request_id" => "r",
          "starts_at_s" => 0,
          "ends_at_s" => 4
        }

        activities = if shared.sites["site"]["demand_s"] > 0, do: [a], else: []
        {:ok, activities, [], %{}, %{}, %{}}
      end

      run_fleet(~w(first second), 4, evaluate)
    end

    assert {:bounded_schedule, report, %{"worker_loss_retries" => 0}} = run.(false)
    assert {:bounded_schedule, ^report, %{"worker_loss_retries" => 1}} = run.(:proposal)

    assert {:bounded_schedule, ^report, %{"worker_loss_retries" => 1, "stale_retries" => 1}} =
             run.(:replan)

    assert [%{"asset_id" => "first"}] = report["activities"]
    assert report["demand"]["credited_s"] == %{"site" => 4}
  end

  test "an early retry is checked against the ledger even when it fails" do
    parent = self()

    for {head_books?, outcome} <- [
          {true, :error},
          {true, :setup_error},
          {false, :error},
          {false, :ok}
        ] do
      attempts = :atomics.new(1, [])

      project = fn asset, _node ->
        fn ->
          if asset.id == "third" and outcome == :setup_error and
               :atomics.add_get(attempts, 1, 1) == 2 do
            send(parent, {:third, 8})
            raise ArgumentError, "early setup failed"
          end

          {nil, nil, nil}
        end
      end

      evaluate = fn asset, [window], _, _, _, shared ->
        remaining = shared.sites["site"]["demand_s"]
        Orbital.MissionAnalysis.Budget.charge!("attitude")

        if {asset.id, remaining} in [{"first", 12}, {"second", 8}] do
          send(parent, {:waiting, asset.id, self()})

          receive do
            :proceed -> :ok
          after
            5_000 -> raise "timed out waiting for test coordinator"
          end
        end

        if asset.id == "third", do: send(parent, {:third, remaining})

        if asset.id == "third" and remaining == 8 and outcome == :error do
          raise ArgumentError, "early verification failed"
        end

        activities =
          for _ <- [asset], asset.id != "second" or head_books? do
            %{
              "asset_id" => asset.id,
              "id" => asset.id,
              "opportunity_id" => window["id"],
              "request_id" => "r",
              "starts_at_s" => 0,
              "ends_at_s" => 4
            }
          end

        {:ok, activities, [], %{}, %{}, %{}}
      end

      task =
        Task.async(fn ->
          try do
            run_fleet(~w(first second third), 12, evaluate, project)
          rescue
            e in ArgumentError -> {:failed, e.message}
          end
        end)

      assert_receive {:waiting, "first", first}, 5_000
      assert_receive {:third, 12}, 5_000
      send(first, :proceed)
      assert_receive {:waiting, "second", second}, 5_000
      assert_receive {:third, 8}, 5_000
      send(second, :proceed)

      case {head_books?, outcome} do
        {false, :error} ->
          assert {:failed, "early verification failed"} = Task.await(task)

        _ ->
          assert {:bounded_schedule, report, times} = Task.await(task)
          assert times["committed_attempt_timings_ms"]["early_replans"] == 1
          assert times["stale_retries"] == 2
          stages = times["committed_attempt_timings_ms"]
          assert stages["stale_early_replans"] == if(head_books?, do: 1, else: 0)
          assert stages["early_replan_callbacks"] == if(outcome == :setup_error, do: 0, else: 1)
          assert stages["early_replan_ms"] > 0
          assert times["peak_active_workers"] <= 3

          assert Enum.map(report["activities"], & &1["asset_id"]) ==
                   if(head_books?, do: ~w(first second third), else: ~w(first third))

          if head_books?, do: assert_receive({:third, 4})
      end
    end
  end

  test "ordered discovery preserves a final empty asset across permuted worker completions" do
    alias Orbital.MissionAnalysis.{Admission, SparseDiscovery}
    alias Orbital.MissionAnalysis.Scheduling.VerifiedFleet
    assets = for id <- ~w(alpha beta gamma idle), do: %{id: id}
    requests = [%{id: "r", subject: %{id: "site"}}]

    budget = %Admission{
      workers: 3,
      batch_work: 10,
      mission_work: 100,
      result_bytes: 1000,
      retained_bytes: 5000,
      spool_bytes: 1000,
      opportunity_spool_bytes: 1000,
      output_bytes: 100_000,
      replay_evaluations: 100
    }

    shard = fn _, _, _, selection ->
      case selection do
        {:replay, _} -> fn -> {nil, nil, nil} end
        _ -> fn -> {nil, nil} end
      end
    end

    policy = %{
      assets: %{},
      resources: nil,
      path_constraints: nil,
      horizon: %{terminals: %{}},
      max_evaluations: 50,
      discovery_shard: shard,
      state_at: nil,
      reference_screen: nil,
      limb_lookup: nil
    }

    opts = %{sites: %{"site" => %{"demand_s" => 4, "priority" => 1}}, site_change_s: 0}
    select = fn asset, _ -> if asset.id == "idle", do: [], else: requests end

    analyze = fn asset, candidates, _ ->
      {:ok,
       Enum.map(candidates, fn r ->
         %{
           "asset_id" => asset.id,
           "request_id" => r.id,
           "opportunities" => [%{"id" => asset.id, "request_id" => r.id}]
         }
       end), Map.new(candidates, &{{asset.id, &1.id}, nil})}
    end

    parent = self()

    results =
      for seed <- 1..5 do
        :rand.seed(:exsss, {seed, 23, 7})
        order = Enum.shuffle(~w(alpha beta gamma))
        delays = order |> Enum.with_index() |> Map.new(fn {id, i} -> {id, (i + 1) * 15} end)

        evaluate = fn asset, windows, _, _, _, options ->
          if options.sites["site"]["demand_s"] > 0 and windows != [] do
            Process.sleep(delays[asset.id])
            send(parent, {:completed, seed, asset.id})
          end

          activities =
            for window <- windows, options.sites["site"]["demand_s"] > 0 do
              %{
                "asset_id" => asset.id,
                "id" => asset.id,
                "opportunity_id" => window["id"],
                "request_id" => "r",
                "starts_at_s" => 0,
                "ends_at_s" => 4
              }
            end

          {:ok, activities, [], %{}, %{},
           %{"idle_status" => if(windows == [], do: "supported", else: :null)}}
        end

        schedule = fn batches, template, project ->
          VerifiedFleet.run(
            batches,
            assets,
            requests,
            template,
            project,
            policy,
            nil,
            opts,
            budget,
            [node()],
            evaluate
          )
        end

        assert {:bounded_schedule, report, stats} =
                 SparseDiscovery.run(
                   assets,
                   requests,
                   {:admit, select, fn _, batch, _ -> length(batch) end, budget, 10},
                   policy,
                   nil,
                   3,
                   {:summary, {:grid, 10}},
                   analyze,
                   :identity,
                   [node()],
                   schedule
                 )

        assert stats["stale_retries"] >= 1
        assert length(stats["asset_planning_times"]) == length(assets)

        assert_in_delta Enum.sum(for t <- stats["asset_planning_times"], do: t["worker_ms"]),
                        stats["scheduling_worker_ms"],
                        0.001

        assert stats["window_full_ms"] >= 0
        assert stats["peak_active_workers"] == 3
        assert stats["peak_uncommitted_assets"] <= stats["uncommitted_asset_limit"]

        assert %{"asset_id" => "idle", "opportunity_count" => 0, "idle_status" => "supported"} =
                 List.last(report["assets"])

        actual =
          for _ <- order do
            assert_receive {:completed, ^seed, id}
            id
          end

        {report, actual}
      end

    assert length(Enum.uniq_by(results, &elem(&1, 0))) == 1
    assert length(Enum.uniq_by(results, &elem(&1, 1))) > 1
  end

  test "distributed replay grants recall unused credits and forfeit a lost worker's wallet" do
    alias Orbital.MissionAnalysis.{Admission, Budget}
    policy = %{max_evaluations: 4, resources: nil, path_constraints: nil}
    parent = self()

    run = fn work ->
      Budget.with_fleet_counters(%{replay_evaluations: 4}, policy, [:other, node()], work)
    end

    assert {:bounded_schedule, nil, %{"replay_callbacks" => %{"endpoint" => 3, "attitude" => 1}}} =
             run.(fn counter ->
               worker =
                 Task.async(fn ->
                   Budget.with_worker_counters(counter, fn ->
                     Budget.charge!("attitude")
                     send(parent, :reserved)

                     receive do
                       :release -> :ok
                     end
                   end)
                 end)

               assert_receive :reserved

               Budget.with_worker_counters(counter, fn ->
                 for _ <- 1..3, do: Budget.charge!("endpoint")
                 error = assert_raise Admission.Rejection, fn -> Budget.charge!("endpoint") end
                 assert %{budget: :replay_evaluations, limit: 4, required: 5} = error
               end)

               send(worker.pid, :release)
               Task.await(worker)
               {:bounded_schedule, nil, %{}}
             end)

    run.(fn counter ->
      {_, ref} =
        spawn_monitor(fn ->
          Budget.with_worker_counters(counter, fn ->
            Budget.charge!("attitude")
            Process.exit(self(), :kill)
          end)
        end)

      assert_receive {:DOWN, ^ref, :process, _, :killed}

      Budget.with_worker_counters(counter, fn ->
        assert_raise Admission.Rejection, fn -> Budget.charge!("endpoint") end
      end)
    end)
  end

  defp score(path, sites),
    do:
      Enum.sum(
        for {id, s} <- sites,
            do:
              s["priority"] *
                min(s["demand_s"], Enum.sum(for w <- path, w.site == id, do: w.stop - w.start))
      )
end
