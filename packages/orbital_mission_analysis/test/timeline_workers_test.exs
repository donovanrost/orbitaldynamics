defmodule Orbital.MissionAnalysis.TimelineWorkersTest do
  use ExUnit.Case, async: false
  alias Orbital.MissionAnalysis.{TimelineCase, Resource.DataStorage}

  @moduletag :integration
  @moduletag timeout: 90_000

  defp worker do
    {:ok, peer, _} = :peer.start_link(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    peer
  end

  defp run(peer, args), do: :peer.call(peer, TimelineCase, :measured, [args])

  @tag :tmp_dir
  test "reordered histories, failed callback and retry, and scalar worker without binding", %{
    tmp_dir: tmp
  } do
    a = worker()
    b = worker()

    try do
      inputs =
        for kind <- [:hand, :seeded, :unknown],
            compact <- [true, false],
            do: TimelineCase.inputs(TimelineCase.history(kind), compact, 0.5)

      expected = Enum.map(inputs, &TimelineCase.run/1)

      for peer <- [a, b] do
        results =
          for args <- Enum.reverse(inputs) do
            {report, counts} = run(peer, args)
            assert (counts["recorder_native_prepared"] || counts["recorder_inputs"] || 0) > 0
            report
          end

        assert Enum.reverse(results) === expected

        bad =
          Map.put(TimelineCase.config(), "downlink_contacts", [
            TimelineCase.contact(1, 4, "a"),
            TimelineCase.contact(2, 5, "b")
          ])

        assert_raise ArgumentError, ~r/overlapping/, fn ->
          :peer.call(peer, DataStorage, :prepare, [nil, nil, bad])
        end
      end

      retry = List.replace_at(hd(inputs), 5, &TimelineCase.worker_sample/2)
      :ok = :peer.call(a, :persistent_term, :put, [{TimelineCase, :fail}, true])
      assert {:resource_evaluation_failed, :interrupted, _} = catch_throw(run(a, retry))
      assert elem(run(b, retry), 0) === hd(expected)

      # Reload from a package copy without priv in a fresh VM.
      c = worker()

      try do
        ebin = Path.join(tmp, "orbital_mission_analysis/ebin")
        File.mkdir_p!(Path.dirname(ebin))
        File.cp_r!(Application.app_dir(:orbital_mission_analysis, "ebin"), ebin)

        true =
          :peer.call(c, :code, :replace_path, [
            :orbital_mission_analysis,
            String.to_charlist(ebin)
          ])

        {report, counts} = run(c, hd(inputs))
        assert report === hd(expected)
        assert is_integer(counts["recorder_unavailable"])
      after
        :peer.stop(c)
      end
    after
      :peer.stop(a)
      :peer.stop(b)
    end
  end
end
