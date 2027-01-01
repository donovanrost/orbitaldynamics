defmodule Orbital.Resources.ProjectionBaselineTest do
  use ExUnit.Case, async: true
  alias Orbital.Resources.ResourceProjection, as: Projection
  alias Orbital.Artifact.Encoding

  @obs %{
    id: "a",
    type: "observe",
    starts_at_s: 10,
    estimated_storage_mb: "10.1",
    estimated_energy_used_wh: 13.25
  }
  @link %{
    id: "b",
    type: "downlink",
    starts_at_s: 10.0,
    estimated_throughput_mb: 30,
    estimated_energy_generated_wh: "8.1"
  }

  defp cases do
    histories = [
      @link,
      @obs,
      %{@obs | estimated_storage_mb: 1.0e-20},
      Map.delete(@link, :starts_at_s),
      Map.put(@link, :allocation_status, "tentative"),
      Map.put(@obs, :status, "cancelled"),
      Map.put(@obs, :approval_status, "rejected")
    ]

    states =
      for s <- [nil, 101], c <- [nil, 0, 100], b <- [nil, 9], w <- [nil, 0, 10] do
        {%{
           storage_used_mb: s,
           storage_capacity_mb: c,
           battery_energy_used_wh: b,
           battery_capacity_wh: w,
           downlink_capacity_mb: 20
         }
         |> Encoding.compact_map(), histories}
      end

    policy =
      for flags <- [
            %{spacecraft_available: false},
            %{antenna_available: false},
            %{payload_available: false},
            %{degraded: true},
            %{suppressed_activity_types: ["observe"]},
            %{incompatible_activity_types: ["downlink"]}
          ],
          do: {flags, histories}

    wide =
      for n <- [
            9_007_199_254_740_991,
            9_007_199_254_740_993,
            18_446_744_073_709_551_615,
            18_446_744_073_709_551_617,
            1.0e290,
            -0.0,
            0.0
          ] do
        {%{
           storage_used_mb: n,
           storage_capacity_mb: n,
           battery_energy_used_wh: n,
           battery_capacity_wh: n
         }, [%{@obs | estimated_storage_mb: n}, %{@link | estimated_throughput_mb: n}]}
      end

    :rand.seed(:exsss, {13, 23, 41})

    random =
      for _ <- 1..300 do
        rows =
          for i <- 1..:rand.uniform(7) do
            Map.merge(Enum.random([@obs, @link]), %{
              id: "r#{i}",
              starts_at_s: :rand.uniform(3),
              estimated_storage_mb: :rand.uniform() * 50,
              estimated_throughput_mb: :rand.uniform() * 50,
              estimated_energy_used_wh: :rand.uniform() * 20,
              estimated_energy_generated_wh: :rand.uniform() * 20
            })
          end

        {%{
           storage_used_mb: :rand.uniform() * 120,
           storage_capacity_mb: 100,
           battery_capacity_wh: 10,
           battery_energy_used_wh: :rand.uniform() * 15,
           downlink_capacity_mb: 28
         }, rows}
      end

    states ++ policy ++ wide ++ random ++ [{%{}, []}]
  end

  test "whole public artifacts match the scalar projection, including numeric types and signed zeros" do
    reports =
      for {summary, rows} <- cases() do
        summary = Map.put(summary, :spacecraft_id, "one")
        rows = Enum.map(rows, &Map.put(&1, :spacecraft_id, "one"))

        [
          Projection.report(rows, [summary]),
          Projection.flow_report(rows, [summary]),
          Projection.roll_forward(summary, rows)
        ]
      end

    fleet =
      Projection.report(
        [Map.put(@obs, :spacecraft_id, "one"), Map.put(@link, :spacecraft_id, "two"), :bad],
        [%{spacecraft_id: "one"}, %{spacecraft_id: "two"}, %{storage_used_mb: -1}]
      )

    all = [fleet | reports]

    assert {digest(:erlang.term_to_binary(all, [:deterministic])),
            digest(Encoding.canonical_json(all))} ==
             {"df61c53fdc33dc15482c20dffe2fcadd8364934b870b957dab602e4c7d6cf606",
              "c93e9b9a6ee6c4e22e0e74a99f54416e37a69eb554be7d7b4ad77421d36e22d2"}
  end

  defp digest(bytes), do: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower)

  test "public errors and eager storage arithmetic" do
    assert_raise ArgumentError, "selected activities must be a list", fn ->
      Projection.roll_forward(%{}, :invalid)
    end

    assert_raise ArgumentError, "roll-forward options must be a keyword list", fn ->
      Projection.roll_forward(%{}, [], :invalid)
    end

    assert_raise ArithmeticError, "bad argument in arithmetic expression", fn ->
      Projection.report([%{@obs | estimated_storage_mb: 1.0e302}], [
        %{storage_capacity_mb: 1, storage_used_mb: 1}
      ])
    end

    # Final fill is finite. The eagerly evaluated fallback still adds start and production first.
    assert_raise ArithmeticError, "bad argument in arithmetic expression", fn ->
      Projection.report(
        [
          %{@link | starts_at_s: 1, estimated_throughput_mb: 1.0e308},
          %{@obs | estimated_storage_mb: 1.0e308}
        ],
        [%{storage_used_mb: 1.0e308}]
      )
    end

    # Each intervening downlink empties the unbounded store, but the produced total overflows.
    assert_raise ArithmeticError, "bad argument in arithmetic expression", fn ->
      Projection.flow_report(
        [
          %{@obs | estimated_storage_mb: 1.0e308},
          %{@link | estimated_throughput_mb: 1.0e308},
          %{@obs | starts_at_s: 11, estimated_storage_mb: 1.0e308}
        ],
        [%{storage_used_mb: 0}]
      )
    end
  end

  test "zero downlink capacity records all demand as shortfall without a margin" do
    [summary] = Projection.report([@link], [%{downlink_capacity_mb: 0}])["projected_resources"]
    [row] = summary["activity_resource_flow"]
    assert row["downlink_shortfall_mb"] === 30.0
    assert summary["projected_downlink_shortfall_mb"] === 30.0
    refute Map.has_key?(row, "downlink_margin_after")
    refute Map.has_key?(summary, "projected_downlink_margin")
  end

  test "malformed capacity evidence keeps chronological and summary error order" do
    summary = %{storage_capacity_mb: 100, storage_used_mb: 10}
    overflow = %{@obs | starts_at_s: 1, estimated_storage_mb: 1.0e302}

    for key <- [:throughput_model, :capacity_model], activity <- [@obs, @link] do
      bad = Map.put(activity, key, 1)

      assert_raise FunctionClauseError, "no function clause matching in Access.get/3", fn ->
        Projection.report([bad], [summary])
      end

      assert_raise ArithmeticError, "bad argument in arithmetic expression", fn ->
        Projection.report([bad, overflow], [summary])
      end

      early = Map.put(bad, :starts_at_s, 0)

      assert_raise FunctionClauseError, "no function clause matching in Access.get/3", fn ->
        Projection.report([overflow, early], [summary])
      end

      first = Map.put(overflow, :spacecraft_id, "first")
      second = Map.put(bad, :spacecraft_id, "second")
      summaries = for id <- ["first", "second"], do: Map.put(summary, :spacecraft_id, id)

      assert_raise ArithmeticError, "bad argument in arithmetic expression", fn ->
        Projection.report([second, first], summaries)
      end

      assert_raise FunctionClauseError, "no function clause matching in Access.get/3", fn ->
        Projection.report([second, first], Enum.reverse(summaries))
      end
    end
  end
end
