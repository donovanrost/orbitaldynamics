defmodule Orbital.MissionAnalysis.RouteFrontierTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.{Admission, Budget, OpportunityPartitions}
  alias OpportunityPartitions.Frontier

  defp run(fold, plan, limit \\ 1_000_000) do
    budget = %{result_bytes: 10_000, retained_bytes: limit, replay_evaluations: 100}
    assets = for id <- ~w(c b a), do: %{id: id}
    owner = self()
    attach = fn pid -> send(owner, {:reader, pid}) end

    result =
      OpportunityPartitions.with_directory(budget, %{}, fn directory ->
        store = OpportunityPartitions.new(directory, budget, [], %{sites: %{}})

        Budget.with_admission(budget, fn ->
          Frontier.with_observer(attach, fn ->
            Frontier.run(
              store,
              assets,
              fn work -> work.() end,
              &Frontier.measure(fn -> fold.(&1) end),
              plan
            )
          end)
        end)
      end)

    assert_received {:reader, pid}
    refute Process.alive?(pid)
    result
  end

  defp complete(store, id, n, last? \\ true) do
    ranges = if id == "b", do: store.assets, else: [{id, 0, 1, 2} | store.assets]
    Frontier.append(%{store | assets: ranges, eligible_count: n}, id, store.eligible_count, last?)
  end

  test "joint search never starts a reader fold and a split asset releases only its last range" do
    owner = self()

    fold = fn store ->
      send(owner, :started)

      Enum.map(OpportunityPartitions.ranges(store), fn {id, _, _, _} ->
        send(owner, {:route, id})
        id
      end)
    end

    assert {:ok, [], %{"discovery_overlap" => "joint"}} =
             run(fold, fn store ->
               store
               |> complete("c", 12)
               |> complete("b", 12)
               |> complete("a", 12)
               |> Frontier.finish()

               {:ok, [], %{}}
             end)

    refute_received :started

    assert {:ok, ["a", "c"], %{"discovery_overlap" => "enabled"}} =
             run(fold, fn store ->
               store = store |> complete("c", 12) |> complete("b", 12) |> complete("a", 13, false)
               assert_receive :started, 1000
               refute_received {:route, _}
               store = complete(store, "a", 14)
               assert_receive {:route, "a"}, 1000
               assert_receive {:route, "c"}, 1000
               {:ok, Frontier.await(Frontier.finish(store)), %{}}
             end)
  end

  defp suspended(store) do
    store = complete(store, "c", 13)
    assert_receive {:checking, pid}, 1000
    wait_for_check(pid, System.monotonic_time(:millisecond) + 1000)
    store
  end

  defp wait_for_check(pid, deadline) do
    case Process.info(pid, [:status, :current_function]) do
      [status: :waiting, current_function: {Frontier, :metadata, 3}] ->
        :ok

      _ ->
        assert System.monotonic_time(:millisecond) < deadline
        Process.sleep(1)
        wait_for_check(pid, deadline)
    end
  end

  defp charging(owner) do
    fn reader ->
      Frontier.step(reader.meter, fn ->
        send(owner, {:checking, self()})
        OpportunityPartitions.reserve(reader, 100)
        OpportunityPartitions.reserve(reader, 1)
      end)
    end
  end

  test "missing final range fails even after a suspended charge consumes its wakeup" do
    owner = self()

    fold = fn store ->
      charging(owner).(store)
      Enum.to_list(OpportunityPartitions.ranges(store))
    end

    assert_raise RuntimeError, ~r/discovery finished without a range for "a"/, fn ->
      run(
        fold,
        fn store ->
          store = suspended(store)
          Frontier.await(Frontier.finish(%{store | metadata_bytes: 0}))
        end,
        101
      )
    end

    assert_received {:reader, pid}
    refute Process.alive?(pid)
  end

  test "the caller cannot debit replay while the reader owns the account" do
    assert_raise RuntimeError, ~r/unused caller replay account/, fn ->
      run(fn _ -> :ok end, fn store ->
        store = complete(store, "c", 13)
        Budget.settle_replay!(1)
        Frontier.await(Frontier.finish(store))
      end)
    end

    assert_received {:reader, pid}
    refute Process.alive?(pid)
  end

  test "uncertain charges wait and use exact final metadata at the original check" do
    plan = fn store ->
      store = suspended(store)
      {:ok, Frontier.await(Frontier.finish(%{store | metadata_bytes: 500})), %{}}
    end

    assert {:ok, :ok,
            %{"route_suspensions" => 1, "route_suspended_step" => 1, "retained_bytes" => 601}} =
             run(charging(self()), plan, 601)
  end

  test "first rejected reservation has the exact sequential charge" do
    error =
      assert_raise Admission.Rejection, fn ->
        run(
          charging(self()),
          fn store ->
            store = suspended(store)
            Frontier.await(Frontier.finish(%{store | metadata_bytes: 500}))
          end,
          600
        )
      end

    assert %{budget: :retained_bytes, stage: :scheduling, required: 601, limit: 600} = error
    assert_received {:reader, pid}
    refute Process.alive?(pid)
  end

  test "discovery cancels a suspended reader and precedes a held reader failure" do
    assert {:error, :discovery} =
             run(
               charging(self()),
               fn store ->
                 suspended(store)
                 {:error, :discovery}
               end,
               600
             )

    owner = self()

    for failure <- [:discovery, :setup] do
      assert {:error, ^failure} =
               run(
                 fn _ ->
                   send(owner, :failed)
                   raise "proposal"
                 end,
                 fn store ->
                   store = complete(store, "c", 13)
                   assert_receive :failed, 1000
                   if failure == :setup, do: Frontier.finish(store)
                   {:error, failure}
                 end
               )
    end
  end
end
