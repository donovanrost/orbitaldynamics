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

    expected = compare_workers(jobs, dir)

    for {_, _, _, result} <- expected do
      assert result.counts.accepted > 0
      assert result.counts.edited > 0
    end
  end

  @tag :tmp_dir
  test "terrestrial fixes and weather-corrected three-way TDM survive fit and filter retry", %{
    tmp_dir: dir
  } do
    source = mixed_source(Path.join(__DIR__, "fixtures"), dir)

    filter =
      Map.merge(source, %{
        "method" => "filter",
        "history" => true,
        "estimator" => %{"covariance" => Matrix.diagonal([1, 1, 1, 1.0e-5, 1.0e-5, 1.0e-5])}
      })

    jobs = [{:batch, source, dir}, {:measurements, filter, dir}]
    [{_, _, _, batch}, _] = results = compare_workers(jobs, dir)
    assert batch.termination == :converged
    assert map_size(batch.mapped_covariances) == 1
    assert Enum.any?(batch.residuals, &(&1.status == :edited))

    for {_, _, files, _} <- results do
      solution = JSON.decode!(files["solution.json"])
      residuals = JSON.decode!(files[solution["references"]["residuals"] <> ".json"])
      assert "range" in residuals["dictionaries"]["type"]
      assert "integrated_rate" in residuals["dictionaries"]["type"]
    end
  end

  defp compare_workers([a, b] = jobs, dir) do
    keys = Enum.map(jobs, fn {_, s, _} -> Encoding.content_digest(s) end)

    [one, two] =
      expected =
      Enum.map(jobs, fn {_, source, _} = job ->
        FilterWorker.run(job, Path.join(dir, Encoding.content_digest(source)), false)
      end)

    for {_, digest, files, _} <- expected do
      assert digest == Encoding.content_digest(JSON.decode!(files["solution.json"]))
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
    expected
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

  defp mixed_source(base, dir) do
    alias Orbital.Astro.{EarthOrientation.Timeline, FrameTransform}
    alias Orbital.EstimationStudy.Inputs
    alias Orbital.Foundation.Frame
    source = JSON.decode!(File.read!(Path.join(base, "manifest.json")))
    doc = JSON.decode!(File.read!("../orbital_fixtures/study_results/tracking_embedded.json"))
    fixes = JSON.decode!(File.read!(Path.join(base, "fixes.json")))["fixes"]

    rows =
      for fix <- fixes do
        {:ok, t} = Inputs.epoch(fix["epoch"])

        {:ok, tr} =
          FrameTransform.prepare(
            Frame.earth_inertial_j2000(),
            Frame.itrf(),
            t,
            Timeline.nominal()
          )

        {r, v} = Enum.split(fix["value"], 3)
        {p, u} = FrameTransform.Prepared.apply(tr, List.to_tuple(r), List.to_tuple(v))
        %{fix | "value" => Tuple.to_list(p) ++ Tuple.to_list(u), "frame" => "itrf"}
      end

    bytes = JSON.encode!(%{"fixes" => rows})
    File.write!(Path.join(dir, "terrestrial.json"), bytes)
    [site] = doc["stations"]
    site = %{site | "longitude_deg" => 83.0}
    rx = %{site | "participant" => "RX", "station_id" => "rx", "longitude_deg" => 84.0}

    tdm =
      doc["tdm"]["content"]
      |> String.replace("MODE =", "PARTICIPANT_3 = RX\nMODE =")
      |> String.replace(
        "PATH = 2,1",
        "PATH = 1,2,3\nINTEGRATION_INTERVAL = 10\nINTEGRATION_REF = END"
      )
      |> String.replace(
        "RANGE = 2000-01-01T12:01:00 640.0",
        "PRESSURE = 2000-01-01T12:00:00 1013.0\nRANGE = 2000-01-01T12:01:00 640.0\nDOPPLER_INTEGRATED = 2000-01-01T12:01:00 0.0\nPRESSURE = 2000-01-01T12:02:00 1013.1"
      )

    tracking =
      Map.merge(doc, %{
        "tdm" => %{"content" => tdm},
        "two_way_scaling" => "half",
        "stations" => [site, rx]
      })

    files = [
      %{"format" => "gnss", "path" => "terrestrial.json", "sha256" => Encoding.sha256_hex(bytes)},
      %{"tracking_input" => tracking, "noise" => %{"range" => 100.0, "integrated_rate" => 10.0}}
    ]

    Map.merge(source, %{"measurements" => files, "earth_orientation" => "nominal_zero"})
  end
end
