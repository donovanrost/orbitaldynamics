defmodule Orbital.DataStorage.LedgerWorkersTest do
  use ExUnit.Case, async: false
  alias Orbital.DataStorage

  defp cases do
    for name <- ["campaign", "illumination"] do
      :json.decode(File.read!("study_results/#{name}_data_budget_v1.json"))
    end
  end

  test "saved campaign and illumination budgets retain complete typed identity" do
    for b <- cases() do
      assert DataStorage.budget(b["assets"], b["policy"]) === b
      assert :ok = DataStorage.replay(b)
    end
  end

  defp worker do
    {:ok, peer, _} = :peer.start_link(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    peer
  end

  defp run(peer, b), do: :peer.call(peer, DataStorage, :budget, [b["assets"], b["policy"]])

  @tag :integration
  test "reverse submission, ordered results and corrected retry on another worker" do
    a = worker()
    b = worker()

    try do
      refute :peer.call(a, :os, :getpid, []) == :peer.call(b, :os, :getpid, [])
      budgets = cases()

      for peer <- [a, b] do
        assert {:ok, _} =
                 :peer.call(peer, Application, :ensure_all_started, [:orbital_data_storage])

        results =
          budgets
          |> Enum.with_index()
          |> Enum.reverse()
          |> Task.async_stream(fn {item, i} -> {i, run(peer, item)} end,
            ordered: false,
            max_concurrency: 2
          )
          |> Enum.map(fn {:ok, pair} -> pair end)
          |> Enum.sort()

        assert results === Enum.with_index(budgets, fn item, i -> {i, item} end)
      end

      item = List.last(budgets)
      [id] = Map.keys(item["assets"])

      invalid =
        update_in(item, ["assets", id, "ledger"], fn rows ->
          offer = Enum.find(rows, &(&1["kind"] == "offer"))
          [offer | rows]
        end)

      assert_raise ArgumentError, "overlapping playback allocations", fn -> run(a, invalid) end
      assert run(b, item) === item
    after
      :peer.stop(a)
      :peer.stop(b)
    end
  end

  @tag :integration
  @tag :tmp_dir
  test "missing adapter cannot produce even an empty ledger report", %{tmp_dir: tmp} do
    peer = worker()

    try do
      ebin = Path.join(tmp, "orbital_data_storage/ebin")
      File.mkdir_p!(Path.dirname(ebin))
      File.cp_r!(Application.app_dir(:orbital_data_storage, "ebin"), ebin)

      true =
        :peer.call(peer, :code, :replace_path, [:orbital_data_storage, String.to_charlist(ebin)])

      assert {:error, :on_load_failure} =
               :peer.call(peer, :code, :ensure_loaded, [Orbital.DataStorage.Native])

      assert catch_error(run(peer, hd(cases()))) == :undef
    after
      :peer.stop(peer)
    end
  end
end
