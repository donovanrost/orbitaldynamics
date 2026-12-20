defmodule Orbital.MissionAnalysis.DiscoveryWorkerTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.{Admission, SparseDiscovery.Worker}

  # The second plan cannot finish until the consumer has observed the first
  # result. No sleeps or assumptions about message order between senders.
  defp stream(owner, first, limit \\ 5) do
    start = fn {%{id: id}, node} ->
      worker =
        Worker.start(node, fn ->
          if id == 2 do
            receive do
              :release -> :ok
            after
              3000 -> raise "blocked behind pending plan"
            end
          end

          {[{id, id + 1, id * 10}],
           fn i, 0 ->
             send(owner, {:grant, i})
             if i == 1, do: first.()
             {:ok, i}
           end}
        end)

      send(owner, {:started, id, worker.pid})
      worker
    end

    reserve = fn id, [{cost, _}], used ->
      send(owner, {:reserve, id, used})
      Admission.check!(:mission_work, :mission, :grid_samples, used + cost, limit, :discovery)
      used + cost
    end

    Worker.stream([{%{id: 1}, node()}, {%{id: 2}, node()}], 2, 1, start, reserve)
  end

  test "the final grant frees its slot without passing a reservation or losing accumulated work" do
    assert [{:charged, {:ok, {:ok, 1}}, 2, 10, _}, {:charged, {:ok, {:ok, 2}}, 3, 20, _}] =
             stream(self(), fn -> :ok end)
             |> Stream.each(fn
               {:charged, {:ok, {:ok, 1}}, _, _, _} ->
                 assert_received {:started, 2, worker}
                 assert_received {:reserve, 1, 0}
                 refute_received {:reserve, 2, _}
                 send(worker, :release)

               _ ->
                 :ok
             end)
             |> Enum.to_list()

    assert_received {:reserve, 2, 2}
    assert_received {:grant, 2}
  end

  test "a mid-stream rejection precedes the next grant and closes the pending worker" do
    error =
      assert_raise Admission.Rejection, fn ->
        stream(self(), fn -> :ok end, 4)
        |> Enum.each(fn _ ->
          assert_received {:started, 2, worker} = msg
          send(self(), msg)
          send(worker, :release)
        end)
      end

    assert %{budget: :mission_work, required: 5, limit: 4} = error
    refute_received {:grant, 2}
    assert_closed()
  end

  test "cancellation, exit and exception clean up even with a stalled plan" do
    assert [_] = Enum.take(stream(self(), fn -> :ok end), 1)
    assert_closed()

    assert catch_throw(Enum.to_list(stream(self(), fn -> exit(:fault) end))) ==
             {:admission_failure, {:discovery_worker_exit, :fault}}

    assert_closed()

    assert_raise RuntimeError, "bad sample", fn ->
      Enum.to_list(stream(self(), fn -> raise "bad sample" end))
    end

    assert_closed()
  end

  test "a failed later plan is never granted, including when a head is ready" do
    owner = self()

    for failure <- [:exit, :raise] do
      start = fn {%{id: id}, node} ->
        w =
          Worker.start(node, fn ->
            if id == 2 do
              case failure do
                :exit -> exit(:bad_plan)
                :raise -> raise "bad plan"
              end
            end

            {[{id, 1, 0}], fn _, _ -> {:ok, id} end}
          end)

        send(owner, {:started, id, w.pid})
        w
      end

      run = fn ->
        Worker.stream([{%{id: 1}, node()}, {%{id: 2}, node()}], 2, 1, start, fn id, _, used ->
          assert id == 1
          used + 1
        end)
        |> Enum.to_list()
      end

      case failure do
        :exit ->
          assert catch_throw(run.()) == {:admission_failure, {:discovery_worker_exit, :bad_plan}}

        :raise ->
          assert_raise RuntimeError, "bad plan", run
      end

      assert_closed()
    end
  end

  test "retention failure at the consumer closes the window before further grants" do
    assert_raise Admission.Rejection, fn ->
      stream(self(), fn -> :ok end)
      |> Enum.each(fn _ ->
        Admission.check!(:retained_bytes, :mission, :bytes, 11, 10, :discovery)
      end)
    end

    refute_received {:grant, 2}
    assert_closed()
  end

  defp buffered(owner, action, reserve, counts \\ %{}) do
    jobs = for i <- 1..6, do: {%{id: i}, node()}

    start = fn {%{id: id}, target} ->
      worker =
        Worker.start(target, fn ->
          batches = for index <- 1..Map.get(counts, id, 1), do: {{id, index}, 1, 0}

          {batches,
           fn pair, _ ->
             send(owner, {:running, pair, self()})
             action.(pair)
             {:ok, pair}
           end}
        end)

      send(owner, {:started, id, worker.pid})
      worker
    end

    Worker.stream(jobs, 2, 2, start, reserve, buffer_results: true)
  end

  defp wait_for_head({1, 1}) do
    receive do
      :release -> :ok
    after
      3000 -> raise "head was never released"
    end
  end

  defp wait_for_head(_), do: :ok

  test "later completions reuse slots up to the result credit limit, then drain in order" do
    owner = self()

    reserve = fn id, costs, used ->
      send(owner, {:reserved, id, used})
      used + length(costs)
    end

    task =
      Task.async(fn ->
        buffered(owner, &wait_for_head/1, reserve, %{5 => 3})
        |> Enum.map(fn {:charged, {:ok, {:ok, pair}}, 1, 0, _} -> pair end)
      end)

    assert_receive {:running, {1, 1}, head}, 1000
    assert_receive {:running, {4, 1}, _}, 1000
    refute_received {:started, 5, _}
    send(head, :release)
    assert Task.await(task) == [{1, 1}, {2, 1}, {3, 1}, {4, 1}, {5, 1}, {5, 2}, {5, 3}, {6, 1}]

    for {id, used} <- Enum.with_index([1, 2, 3, 4, 5, 6]) do
      expected = if id == 6, do: used + 2, else: used
      assert_received {:reserved, ^id, ^expected}
      assert_received {:started, ^id, pid}
      refute Process.alive?(pid)
    end
  end

  test "rejection on a replacement closes the blocked head without granting the rejected job" do
    reserve = fn id, _, used ->
      Admission.check!(:mission_work, :mission, :grid_samples, used + 1, 2, :discovery)
      id
    end

    error =
      assert_raise Admission.Rejection, fn ->
        buffered(self(), &wait_for_head/1, reserve) |> Enum.to_list()
      end

    assert error.required == 3
    refute_received {:running, {3, _}, _}
    assert_received {:started, 3, third}
    refute Process.alive?(third)
    assert_closed()
  end

  test "worker exceptions and kills close the entire buffered window" do
    for failure <- [:kill, :raise] do
      action = fn
        {1, 1} -> if failure == :kill, do: Process.exit(self(), :kill), else: raise("bad sample")
        _ -> :ok
      end

      run = fn -> buffered(self(), action, fn id, _, _ -> id end) |> Enum.to_list() end

      case failure do
        :kill ->
          assert catch_throw(run.()) == {:admission_failure, {:discovery_worker_exit, :killed}}

        :raise ->
          assert_raise RuntimeError, "bad sample", run
      end

      assert_closed()
    end
  end

  defp assert_closed do
    for id <- [1, 2] do
      assert_received {:started, ^id, pid}
      refute Process.alive?(pid)
    end

    refute_received {:DOWN, _, :process, _, _}
    refute_received {_, :result, _}
  end
end
