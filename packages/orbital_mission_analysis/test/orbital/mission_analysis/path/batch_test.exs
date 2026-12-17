defmodule Orbital.MissionAnalysis.Path.BatchTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.{Admission, Budget}
  alias Orbital.MissionAnalysis.Path.Batch
  alias Orbital.MissionAnalysis.Support.SampleMesh

  test "regrouping exact ticks preserves every boundary and a short last interval" do
    for a <- [0.0, 820_500_000.1234567], h <- [0.25, 1.0, 5.0], d <- [0.125, 100.0, 300.125] do
      b = a + d
      assert Batch.regular?(a, b, h)
      n = ceil((b - a) / h) - 1

      assert Enum.to_list(SampleMesh.epochs(a, b, h, [a, b], :path)) ==
               for(i <- 0..n, do: a + i * h) ++ [b]
    end

    refute Batch.regular?(0.1, 600.1, 0.25)
    refute Batch.regular?(0.0, 600.0, 0.1)
  end

  for {mission, path, expected} <- [
        {100, 12, :path_evaluations},
        {12, 100, :replay_evaluations}
      ] do
    test "bulk reservations are permanent and enforce #{expected}" do
      {mission, path, expected} = unquote(Macro.escape({mission, path, expected}))
      policy = %{max_evaluations: 100, resources: nil, path_constraints: %{max_evaluations: path}}

      Budget.with_fleet_counters(%{replay_evaluations: mission}, policy, [node()], fn counter ->
        Task.async(fn ->
          Budget.with_worker_counters(counter, fn ->
            assert Budget.batch_allowed?(12)
            Budget.charge_batch!(10)
          end)
        end)
        |> Task.await()

        Budget.with_worker_counters(counter, fn ->
          refute Budget.batch_allowed?(3)
          assert Budget.batch_allowed?(2)
          Budget.charge!("path")
          error = assert_raise Admission.Rejection, fn -> Budget.charge_batch!(2) end
          assert error.budget == expected
          assert error.required == 13
        end)
      end)
    end
  end
end
