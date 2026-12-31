defmodule Orbital.EstimationStudy.FilterWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.EstimationStudy.FilterWorker
  alias Orbital.Artifact.Encoding
  alias Orbital.Foundation.Matrix

  @tag :tmp_dir
  test "matched peers reproduce both filters and retry a lost publication", %{tmp_dir: dir} do
    base = Path.join(__DIR__, "fixtures")
    source = JSON.decode!(File.read!(Path.join(base, "manifest.json")))

    [a, b] =
      jobs =
      for method <- [:extended, :unscented] do
        config = %{
          "filter" => to_string(method),
          "covariance" => Matrix.diagonal([1, 1, 1, 1.0e-5, 1.0e-5, 1.0e-5])
        }

        {method,
         Map.merge(source, %{
           "method" => "filter_smoothed",
           "history" => true,
           "estimator" => config
         }), base}
      end

    keys = Enum.map(jobs, fn {_, s, _} -> Encoding.content_digest(s) end)

    [one, two] =
      expected =
      Enum.map(jobs, fn {method, _, _} = job ->
        FilterWorker.run(job, Path.join(dir, to_string(method)), false)
      end)

    for {_, digest, files, result} <- expected do
      assert digest == Encoding.content_digest(JSON.decode!(files["solution.json"]))
      assert result.counts.accepted > 0
      assert result.counts.edited > 0
    end

    assert :error = assemble(keys, [one])
    assert :error = assemble(keys, [one, one, two])
    assert :error = assemble(keys, [one, put_elem(two, 0, "unknown")])

    first = start_worker()
    second = start_worker()
    assert :peer.call(first, System, :pid, []) != :peer.call(second, System, :pid, [])

    for peer <- [first, second] do
      assert :peer.call(peer, FilterWorker, :identity, []) == FilterWorker.identity()
    end

    for {left, right, prefix} <- [{first, second, "first"}, {second, first, "swapped"}] do
      pending = hold(left, a, Path.join(dir, prefix <> "-a"))
      later = remote(right, b, Path.join(dir, prefix <> "-b"))
      :peer.call(left, :erlang, :send, [:filter_result, :deliver])
      assert encode(assemble(keys, [later, Task.await(pending)])) == encode(expected)
    end

    lost = hold(first, a, Path.join(dir, "lost"))
    later = remote(second, b, Path.join(dir, "retained"))
    :ok = :peer.stop(first)
    assert :lost = Task.await(lost)
    retry = remote(second, a, Path.join(dir, "retry"))
    assert encode(assemble(keys, [later, retry])) == encode(expected)
  end

  defp encode(result), do: :erlang.term_to_binary(result, [:deterministic])

  defp assemble(keys, results) do
    if Enum.sort(Enum.map(results, &elem(&1, 0))) == Enum.sort(keys) do
      Enum.map(keys, &List.keyfind(results, &1, 0))
    else
      :error
    end
  end

  defp start_worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_estimation_study])
    peer
  end

  defp remote(peer, job, dir), do: :peer.call(peer, FilterWorker, :run, [job, dir, false], 15_000)

  defp hold(peer, job, dir) do
    task =
      Task.async(fn ->
        try do
          :peer.call(peer, FilterWorker, :run, [job, dir, true], 15_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(10)
             is_pid(:peer.call(peer, Process, :whereis, [:filter_result]))
           end)

    task
  end
end
