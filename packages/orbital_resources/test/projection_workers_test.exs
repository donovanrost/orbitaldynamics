defmodule Orbital.Resources.ProjectionWorkersTest do
  use ExUnit.Case, async: false
  alias Orbital.Resources.ResourceProjection

  @moduletag :integration
  @moduletag timeout: 90_000

  defp worker do
    {:ok, peer, _} = :peer.start_link(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    peer
  end

  defp run(peer, args), do: :peer.call(peer, ResourceProjection, :report, args)
  defp bytes(report), do: :erlang.term_to_binary(report, [:deterministic])

  @summary %{
    storage_used_mb: 95,
    storage_capacity_mb: 100,
    battery_energy_used_wh: 9,
    battery_capacity_wh: 10
  }
  @obs %{id: "observe", type: "observe", estimated_storage_mb: 10, estimated_energy_used_wh: 2}

  test "complete reports survive swapped workers, reversed submission and retry" do
    a = worker()
    b = worker()

    try do
      for peer <- [a, b] do
        assert {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_resources])
      end

      cases =
        [
          [[@obs], [@summary]],
          [[@obs], [Map.delete(@summary, :storage_capacity_mb)]],
          [[@obs], [%{}]],
          [List.duplicate(@obs, 257), [@summary]]
        ]
        |> Enum.concat(Enum.map(Orbital.Resources.ProjectionCases.cases(), &elem(&1, 1)))
        |> Enum.with_index()

      expected =
        Map.new(cases, fn {args, i} -> {i, bytes(apply(ResourceProjection, :report, args))} end)

      for {order, workers} <- [{cases, [a, b]}, {Enum.reverse(cases), [b, a]}] do
        actual =
          order
          |> Task.async_stream(
            fn {args, i} ->
              {i, bytes(run(Enum.at(workers, rem(i, 2)), args))}
            end,
            ordered: false,
            max_concurrency: 2
          )
          |> Map.new(fn {:ok, result} -> result end)

        assert actual == expected
      end

      invalid = [[%{@obs | estimated_storage_mb: 1.0e302}], [@summary]]
      assert_raise ArithmeticError, fn -> apply(ResourceProjection, :report, invalid) end

      for peer <- [a, b] do
        assert_raise ArithmeticError, fn -> run(peer, invalid) end
      end

      for {args, i} <- cases, do: assert(bytes(run(b, args)) == expected[i])
    after
      :peer.stop(a)
      :peer.stop(b)
    end
  end

  @tag :tmp_dir
  test "a missing library cannot yield a projection", %{tmp_dir: tmp} do
    peer = worker()

    try do
      ebin = Path.join(tmp, "orbital_resources/ebin")
      File.mkdir_p!(Path.dirname(ebin))
      File.cp_r!(Application.app_dir(:orbital_resources, "ebin"), ebin)

      true =
        :peer.call(peer, :code, :replace_path, [:orbital_resources, String.to_charlist(ebin)])

      assert {:error, :on_load_failure} =
               :peer.call(peer, :code, :ensure_loaded, [Orbital.Resources.Native])

      assert catch_error(run(peer, [[@obs], [@summary]])) == :undef
    after
      :peer.stop(peer)
    end
  end
end
