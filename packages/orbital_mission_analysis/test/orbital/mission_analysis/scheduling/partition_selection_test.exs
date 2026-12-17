defmodule Orbital.MissionAnalysis.Scheduling.PartitionSelectionTest do
  use ExUnit.Case, async: true

  alias Orbital.MissionAnalysis.OpportunityPartitions, as: Partitions
  alias Orbital.MissionAnalysis.Scheduling.SharedDemand

  test "the joint search and ordered asset routes agree with the list planner at the threshold" do
    sites = %{
      "red" => %{"priority" => 2, "demand_s" => 4},
      "blue" => %{"priority" => 1, "demand_s" => 4},
      "idle" => %{"priority" => 0, "demand_s" => 0}
    }

    # The first asset in routing order can serve either site. Only the joint
    # search leaves red for the spacecraft whose manifest entry comes first.
    requests =
      for site <- Map.keys(sites),
          do: %{id: site, subject: %{id: site}, duration_s: 4}

    budget = %{workers: 4, opportunity_spool_bytes: 1_000_000, retained_bytes: 1_000_000}

    for eligible <- [12, 13] do
      result =
        Partitions.with_directory(budget, %{}, fn directory ->
          store = Partitions.new(directory, budget, requests, %{sites: sites})

          inputs =
            [{"demo-2", "red"}, {"demo-10", "red"}, {"demo-10", "blue"}] ++
              for(i <- 1..(eligible - 3), do: {"idle-#{i}", "idle"})

          windows =
            for {asset, site} <- inputs,
                do: %{
                  "asset" => asset,
                  "id" => asset <> site,
                  "site" => site,
                  "start_s" => 0,
                  "end_s" => 4
                }

          store =
            Enum.reduce(inputs ++ [{"short", "idle"}], store, fn {asset, site}, acc ->
              window = %{
                "asset_id" => asset,
                "request_id" => site,
                "id" => asset <> site,
                "starts_at_s" => 0,
                "ends_at_s" => if(asset == "short", do: 3, else: 4)
              }

              row = %{"request_id" => site, "asset_id" => asset, "opportunities" => [window]}
              Partitions.append(acc, asset, [row], %{{asset, site} => {:value, :session}})
            end)

          assert store.eligible_count == eligible

          {4, reader, ranges} = Partitions.readers(store)

          assert Enum.flat_map(
                   ranges,
                   &Partitions.with_rows(reader, &1, fn rows -> Enum.to_list(rows) end)
                 ) ==
                   Enum.to_list(Partitions.rows(store))

          tight = %{
            store
            | budget: %{budget | retained_bytes: store.metadata_bytes + store.largest_frame}
          }

          assert {1, _, ^ranges} = Partitions.readers(tight)

          selected =
            SharedDemand.select_groups(Partitions.groups(store), eligible, sites, 2, 4, 0, fn _ ->
              :ok
            end)

          if eligible > 12 do
            options = %{sites: sites, workers: 2, site_change_s: 2}
            requests = Map.new(requests, &{&1.id, &1})

            run = fn refuse ->
              SharedDemand.fold_routes(store, nil, options, 0, requests, [], fn rows,
                                                                                sessions,
                                                                                seen ->
                for row <- rows,
                    do: assert(sessions[{row["asset_id"], row["request_id"]}] == :session)

                {:ok, seen ++ Enum.map(rows, & &1["id"]),
                 Enum.reject(rows, &(&1["asset_id"] == refuse))}
              end)
            end

            assert run.(nil) == ["demo-10red"]
            assert run.("demo-10") == ["demo-10red", "demo-2red"]
          end

          expected = SharedDemand.plan!(windows, sites, 2, 4)["selected"]
          assert Enum.sort(selected) == expected

          assert Enum.map(Partitions.rows(store), & &1["asset_id"]) ==
                   Enum.map(inputs, &elem(&1, 0)) ++ ["short"]

          {rows, sessions} = Partitions.load(store, selected, nil)
          assert Enum.sort(Enum.map(rows, & &1["id"])) == expected
          assert Enum.all?(rows, &(sessions[{&1["asset_id"], &1["request_id"]}] == :session))
          expected
        end)

      if eligible == 12 do
        assert "demo-2red" in result and "demo-10blue" in result
      else
        assert "demo-10red" in result
      end
    end
  end

  test "a routing partition must fit across batches before it is loaded" do
    budget = %{opportunity_spool_bytes: 1_000_000, retained_bytes: 1_000_000}
    shared = %{sites: %{"s" => %{"priority" => 1, "demand_s" => 100}}}
    req = %{id: "r", subject: %{id: "s"}, duration_s: 1}

    Partitions.with_directory(budget, shared, fn io ->
      store = Partitions.new(io, budget, [req], shared)

      row = fn i ->
        %{
          "asset_id" => "a",
          "request_id" => "r",
          "opportunities" => [%{"id" => "w#{i}", "starts_at_s" => i, "ends_at_s" => i + 1}]
        }
      end

      sessions = %{{"a", "r"} => {:value, 1}}
      store = Enum.reduce(1..14, store, &Partitions.append(&2, "a", [row.(&1)], sessions))
      [{_, _, _, group_bytes}] = store.assets
      required = store.metadata_bytes + group_bytes
      tight = %{store | budget: %{budget | retained_bytes: required - 1}}

      error =
        assert_raise Orbital.MissionAnalysis.Admission.Rejection, fn ->
          Enum.to_list(Partitions.groups(tight))
        end

      assert {error.budget, error.required, error.stage} ==
               {:retained_bytes, required, :scheduling}

      assert [windows] =
               Enum.to_list(
                 Partitions.groups(%{tight | budget: %{budget | retained_bytes: required}})
               )

      assert length(windows) == 14

      error =
        assert_raise Orbital.MissionAnalysis.Admission.Rejection, fn ->
          Partitions.append(tight, "a", [row.(15)], sessions)
        end

      assert error.stage == :discovery and error.required > required
    end)
  end

  test "closing the owner releases the partition file on success, error and process death" do
    parent = self()

    run = fn action ->
      Orbital.MissionAnalysis.Scratch.with_directory("orbital-partition-test-", fn dir, _ ->
        File.write!(Path.join(dir, "partitions"), "data")
        send(parent, {:directory, dir})
        action.()
      end)
    end

    assert :done == run.(fn -> :done end)
    assert_receive {:directory, path}
    refute File.exists?(path)
    assert_raise RuntimeError, "abort", fn -> run.(fn -> raise "abort" end) end
    assert_receive {:directory, failed}
    refute File.exists?(failed)

    pid = spawn(fn -> run.(fn -> Process.sleep(:infinity) end) end)
    assert_receive {:directory, abandoned}
    {:monitors, monitors} = Process.info(pid, :monitors)
    [{:process, keeper}] = monitors
    ref = Process.monitor(keeper)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^ref, :process, ^keeper, :normal}, 1000
    refute File.exists?(abandoned)
  end
end
