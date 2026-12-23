defmodule Orbital.MissionAnalysis.ContactsTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Scheduling.{Contacts, ContactLedger}

  def contact_rate(s), do: s.rate

  defp demand(asset, members, opts \\ %{}) do
    Map.merge(
      %{
        "assets" => [asset],
        "members" => members,
        "priority" => 1,
        "min_session_s" => 10,
        "max_session_s" => 100,
        "starts_at_s" => 0,
        "ends_at_s" => 100,
        "min_gap_s" => 0,
        "kind" => "link_s",
        "amount" => 100,
        "period_s" => 100
      },
      opts
    )
  end

  defp run(ds, windows, opts \\ []) do
    terminal = %{
      "antennas" => Keyword.get(opts, :antennas, 1),
      "setup_s" => Keyword.get(opts, :setup, 0),
      "teardown_s" => Keyword.get(opts, :teardown, 0)
    }

    assets =
      Map.new(windows, fn {_, a, _, _, _, _} ->
        {a, %{"handover_s" => Keyword.get(opts, :handover, 0)}}
      end)

    terminals = Map.new(windows, fn {_, _, t, _, _, _} -> {t, terminal} end)

    requests =
      Map.new(windows, fn {id, _, t, _, _, _} -> {id, %{subject: %{id: t}, model: __MODULE__}} end)

    sessions = Map.new(windows, fn {id, a, _, _, _, rate} -> {{a, id}, %{rate: rate}} end)

    rows =
      Enum.with_index(windows, fn {id, a, _, l, r, _}, i ->
        %{
          "id" => "w#{i}",
          "request_id" => id,
          "asset_id" => a,
          "starts_at_s" => l,
          "ends_at_s" => r
        }
      end)

    plan = %{
      "sample_step_s" => 5,
      "retry_step_s" => 10,
      "max_retries" => Keyword.get(opts, :max_retries, 3),
      "assets" => assets,
      "terminals" => terminals,
      "demands" => ds
    }

    stop = Enum.max(Enum.map(ds, fn {_, d} -> d["ends_at_s"] end))

    trial = fn row, {:ok, a, d, b, c} ->
      if row["starts_at_s"] < Keyword.get(opts, :ready_at, 0) or
           row["ends_at_s"] - row["starts_at_s"] > Keyword.get(opts, :physical_limit, stop) do
        {:cont, {:ok, a, [%{"reason" => "refused"} | d], b, c}}
      else
        {:cont, {:ok, [%{"id" => row.session_id} | a], [%{"reason" => "selected"} | d], b, c}}
      end
    end

    {:ok, _, _, _, cache} =
      Contacts.run(
        rows,
        requests,
        sessions,
        %{
          plan: plan,
          start: 0,
          stop: stop,
          sample: fn _, t ->
            if t == opts[:dip], do: :ineligible, else: %{"margin_db" => 2}
          end
        },
        0,
        {:ok, [], [], %{}, %{}},
        trial
      )

    {rows, counts} = cache.site_search

    ContactLedger.summarize(
      plan,
      Enum.map(rows, &Map.put(&1, "playback_bit", 0)),
      requests,
      stop
    )
    |> Map.put("attempts", counts)
  end

  test "transient refusals retry inside the same pass up to the declared limit" do
    ds = %{"d" => demand("a", ["m"], %{"amount" => 20})}
    windows = [{"m", "a", "t", 0, 100, 1}]
    late = run(ds, windows, ready_at: 19)
    assert [%{"starts_at_s" => 20}] = late["sessions"]
    assert late["attempts"] == %{"refusals" => 2, "retries" => 2}
    exhausted = run(ds, windows, ready_at: 19, max_retries: 1)
    assert exhausted["sessions"] == []
    assert exhausted["demands"]["d"]["unmet"] == 20
    assert exhausted["attempts"] == %{"refusals" => 2, "retries" => 1}
  end

  test "an interior margin dip caps the trial or defers it past the failure" do
    ds = %{"d" => demand("a", ["m"], %{"amount" => 40})}
    windows = [{"m", "a", "t", 0, 100, 1}]
    capped = run(ds, windows, dip: 20)

    assert [%{"ends_at_s" => 15, "samples" => samples}, %{"starts_at_s" => 25}] =
             capped["sessions"]

    assert Enum.map(samples, & &1["epoch_s"]) == [0, 5, 10, 15]
    assert capped["demands"]["d"]["met"]
    assert [%{"starts_at_s" => 11}] = run(ds, windows, dip: 10)["sessions"]
  end

  test "one spacecraft can use a second lane during the first lane's teardown" do
    d = demand("a", ["radio"], %{"max_session_s" => 10, "amount" => 20})
    ledger = run(%{"d" => d}, [{"radio", "a", "t", 0, 22, 2}], antennas: 2, setup: 2, teardown: 3)

    assert [%{"lane" => 1, "ends_at_s" => 12}, %{"lane" => 2, "starts_at_s" => 12}] =
             ledger["sessions"]

    assert ledger["terminals"]["t"]["peak_occupancy"] == 2
  end

  test "scarcity counts distinct pairs, not clocks" do
    ds = %{"flex" => demand("b", ["b1", "b2"]), "only" => demand("a", ["a1", "a2"])}

    ledger =
      run(ds, [
        {"b1", "b", "east", 0, 100, 8},
        {"b2", "b", "west", 0, 100, 8},
        {"a1", "a", "east", 0, 100, 8},
        {"a2", "a", "east", 0, 100, 9}
      ])

    assert [%{"request_id" => "a2", "scarcity" => 1}, %{"request_id" => "b2"}] =
             ledger["sessions"]

    assert Enum.all?(ledger["demands"], fn {_, d} -> d["met"] end)
  end

  test "a new clock pays setup and teardown and only the chosen clock earns credit" do
    d = demand("a", ["slow", "fast"], %{"kind" => "volume_bit", "amount" => 160})

    ledger =
      run(%{"d" => d}, [{"slow", "a", "t", 0, 100, 2}, {"fast", "a", "t", 0, 22, 5}],
        setup: 2,
        teardown: 3
      )

    assert [
             %{"starts_at_s" => 2, "ends_at_s" => 22, "volume_bit" => 100},
             %{"starts_at_s" => 27, "ends_at_s" => 57, "volume_bit" => 60}
           ] = ledger["sessions"]

    assert ledger["demands"]["d"]["met"]
  end

  test "last lane lookahead defers a too-short session and resumes after the priority pass" do
    ds = %{
      "low" => demand("a", ["l"]),
      "high" => demand("b", ["h"], %{"priority" => 2, "amount" => 20})
    }

    ledger =
      run(ds, [{"l", "a", "t", 0, 100, 1}, {"h", "b", "t", 12, 32, 1}], setup: 2, teardown: 3)

    assert [%{"starts_at_s" => 12}, %{"starts_at_s" => 37, "ends_at_s" => 97}] =
             ledger["sessions"]

    assert ledger["demands"]["low"]["unmet"] == 40
    parallel = run(ds, [{"l", "a", "t", 0, 100, 1}, {"h", "b", "t", 12, 32, 1}], antennas: 2)

    assert [%{"starts_at_s" => 0, "ends_at_s" => 100}, %{"starts_at_s" => 12}] =
             parallel["sessions"]
  end

  test "two days and a partial day share a continuous window and cross-period gaps" do
    stop = 216_000

    d =
      demand("a", ["m"], %{
        "ends_at_s" => stop,
        "period_s" => 86400,
        "amount" => 60,
        "max_gap_s" => 86400
      })

    ledger = run(%{"d" => d}, [{"m", "a", "t", 20, stop, 1}])
    summary = ledger["demands"]["d"]
    assert Enum.map(summary["periods"], & &1["target"]) == [60, 60, 30]
    assert summary["met"]
    assert Enum.map(ledger["sessions"], & &1["starts_at_s"]) == [20, 86400, 172_800]

    clipped =
      run(%{"d" => %{d | "max_session_s" => 86400, "amount" => 86400}}, [
        {"m", "a", "t", 20, stop, 1}
      ])

    assert Enum.map(clipped["sessions"], & &1["ends_at_s"]) == [86400, 172_800, 216_000]
    gap = run(%{"d" => d}, [{"m", "a", "t", 20, 100, 1}, {"m", "a", "t", 86500, stop, 1}])
    refute gap["demands"]["d"]["met"]

    assert Enum.any?(
             gap["demands"]["d"]["gaps"],
             &(&1["kind"] == "cross_period" and &1["length_s"] == 86420)
           )
  end

  test "extra service approaches the cadence deadline and yields to a tied quota" do
    ds = %{
      "a" => demand("a", ["x"], %{"amount" => 10, "max_gap_s" => 30}),
      "b" => demand("b", ["y"], %{"amount" => 10})
    }

    ledger = run(ds, [{"x", "a", "t", 0, 100, 1}, {"y", "b", "t", 40, 50, 1}])
    assert Enum.map(ledger["sessions"], & &1["starts_at_s"]) == [0, 40, 50, 90]
    refute ledger["demands"]["a"]["met"]
    assert ledger["demands"]["b"]["met"]
  end

  test "fallback preserves the prefix and station changes respect asset handover" do
    ledger =
      run(
        %{"d" => demand("a", ["east", "west"], %{"amount" => 20})},
        [{"east", "a", "e", 0, 20, 1}, {"west", "a", "w", 10, 100, 1}],
        physical_limit: 10,
        handover: 7,
        teardown: 2
      )

    assert [%{"ends_at_s" => 10}, %{"starts_at_s" => 17}] = ledger["sessions"]
    assert length(ledger["assets"]["a"]["handovers"]) == 1
  end
end
