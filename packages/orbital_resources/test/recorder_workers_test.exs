defmodule Orbital.Resources.RecorderWorkersTest do
  use ExUnit.Case, async: false
  alias Orbital.Resources.ResourceStateTrace

  @moduletag :integration
  @moduletag timeout: 90_000

  defp worker do
    {:ok, peer, _} = :peer.start_link(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    peer
  end

  defp run(peer, rows, initial) do
    :peer.call(peer, ResourceStateTrace, :trace, [rows, initial])
  end

  test "two workers replay whole traces in input order and explicitly retry failed input" do
    a = worker()
    b = worker()

    try do
      refute :peer.call(a, :os, :getpid, []) == :peer.call(b, :os, :getpid, [])

      cases =
        :json.decode(File.read!("test/fixtures/recorder_traces.json")) ++
          :json.decode(File.read!("test/fixtures/energy_traces.json"))

      expected = for [_, _, trace] <- cases, do: trace["id"]

      for peer <- [a, b] do
        assert {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_resources])

        results =
          cases
          |> Enum.with_index()
          |> Enum.reverse()
          |> Task.async_stream(
            fn {[rows, initial, _], index} ->
              {index, run(peer, rows, initial)["id"]}
            end,
            ordered: false,
            max_concurrency: 2
          )
          |> Enum.map(fn {:ok, pair} -> pair end)
          |> Enum.sort()

        assert results == Enum.with_index(expected, fn id, i -> {i, id} end)
      end

      [rows, initial, trace] = Enum.at(cases, 1)

      assert_raise ArgumentError, fn ->
        run(a, rows, Map.put(initial, "storage_capacity_mb", 0))
      end

      assert run(b, rows, initial) === trace
    after
      :peer.stop(a)
      :peer.stop(b)
    end
  end

  @tag :tmp_dir
  test "a worker without the energy library cannot return a trace", %{tmp_dir: tmp} do
    peer = worker()

    try do
      ebin = Path.join(tmp, "orbital_resources/ebin")
      File.mkdir_p!(Path.dirname(ebin))
      File.cp_r!(Application.app_dir(:orbital_resources, "ebin"), ebin)

      true =
        :peer.call(peer, :code, :replace_path, [:orbital_resources, String.to_charlist(ebin)])

      assert {:error, :on_load_failure} =
               :peer.call(peer, :code, :ensure_loaded, [ResourceStateTrace.Energy.Native])

      [rows, initial, _] =
        :json.decode(File.read!("test/fixtures/recorder_traces.json")) |> Enum.at(1)

      assert catch_error(run(peer, rows, initial)) == :undef
    after
      :peer.stop(peer)
    end
  end

  @tag :tmp_dir
  test "a worker without the native library cannot return a trace", %{tmp_dir: tmp} do
    peer = worker()

    try do
      ebin = Path.join(tmp, "orbital_data_storage/ebin")
      File.mkdir_p!(Path.dirname(ebin))
      File.cp_r!(Application.app_dir(:orbital_data_storage, "ebin"), ebin)

      true =
        :peer.call(peer, :code, :replace_path, [:orbital_data_storage, String.to_charlist(ebin)])

      assert {:error, :on_load_failure} =
               :peer.call(peer, :code, :ensure_loaded, [Orbital.DataStorage.Native])

      [rows, initial, _] =
        :json.decode(File.read!("test/fixtures/recorder_traces.json")) |> Enum.at(1)

      assert catch_error(run(peer, rows, initial)) == :undef
    after
      :peer.stop(peer)
    end
  end
end
