defmodule Orbital.Optimization.RankingTest do
  use ExUnit.Case, async: true
  alias Orbital.Optimization.{LocalSearch, RankingReference}

  defp event(value) do
    Process.put(:events, [value | Process.get(:events, [])])
    if Process.get(:fail) == value, do: raise("callback failed")
  end

  def prepare(mask, rows) do
    event({:prepare, Enum.map(rows, & &1["score"])})
    mask
  end

  def mode do
    event(:mode)
    "test"
  end

  def evaluate(row, mask) do
    i = row["generation_index"]
    event({:evaluate, i})
    %{"eligible" => Enum.at(mask, i)}
  end

  def model_limits(limits) do
    event(:limits)
    limits
  end

  def assumptions(_) do
    event(:assumptions)
    %{}
  end

  def result_fields(_, winner, _, _) do
    event({:result, winner["rank"]})
    %{}
  end

  defp run(rows, direction \\ :maximize, mask \\ [true, true, true]) do
    Process.put(:events, [])

    LocalSearch.explainable(
      %{x: 0},
      fn %{"x" => x} ->
        event({:score, x})
        Map.fetch!(Map.new(Enum.zip([0, -1, 1], rows)), x)
      end,
      steps: %{x: 1},
      objective_direction: direction,
      feasibility: {__MODULE__, mask}
    )
  end

  test "two-limb conversion and the standalone example agree with the ground caller" do
    alias Orbital.Optimization.RankingWorker
    assert RankingWorker.halfway() == :ok
    assert RankingWorker.rounding() == [true, true, true]
    report = RankingWorker.report(:maximize)
    assert Enum.map(report["alternatives"], & &1["generation_index"]) == [1, 0, 2]
    assert report["improvement_from_seed"] === 0.0
    assert report["improved"] == false
  end

  test "the binding compares with the supplied seed position for either integer domain" do
    for x <- [1, Integer.pow(2, 140)] do
      assert {2, [{0, :selected, ^x}, {1, :worse, 0}], ^x} =
               LocalSearch.Native.rank([{"best", 1, x, true}, {"seed", 0, 0, true}], :maximize, 1)
    end
  end

  test "named reduction starts at integer zero and rounds only on reaching a float" do
    n = Integer.pow(2, 53)
    big = Integer.pow(2, 100)
    max = Integer.pow(2, 63) - 1

    for {terms, expected} <- [
          {%{a: 1.0e16, b: 1, c: -1.0e16}, 0.0},
          {%{"B" => 1.0e16, "a" => -1.0e16, "z" => 1}, 1.0},
          {%{a: n, b: 1, c: 1, d: 0.0}, 9_007_199_254_740_994.0},
          {%{a: 0.0, b: n, c: 1, d: 1}, 9_007_199_254_740_992.0},
          {%{a: max, b: max}, 18_446_744_073_709_551_614},
          {%{a: -max - 1, b: max}, -1},
          {%{a: big, b: -big}, 0},
          {%{a: -0.0}, 0.0}
        ] do
      assert run([terms, terms, terms])["seed_score"] === expected
    end
  end

  test "exact, near and rejected ties retain the original order and explanations" do
    tied = run([%{a: 1}, %{a: 1.0}, %{a: 2}], :maximize, [true, true, false])
    assert tied["selected_id"] == "local:seed"

    assert Enum.at(tied["alternatives"], 1)["selection_explanation"] ==
             "equal_score_later_generation_order_or_id"

    assert run([%{a: 0.1, b: 0.2}, %{a: 0.3}, %{a: 1}], :minimize)["selected_id"] ==
             "local:x:decrease"

    rows = [%{a: 5}, %{a: 2}, %{a: 3}]
    report = run(rows, :maximize, [false, true, true])
    assert report["feasibility_transition"]["to_alternative_id"] == "local:x:increase"
    assert report["improvement_from_seed"] == nil
    assert run(rows, :maximize, [false, false, false])["selected_id"] == nil
  end

  test "differential ordering, deltas, explanations and eligibility" do
    :rand.seed(:exsss, {3, 7, 19})
    wide = Integer.pow(2, 130)
    n = Integer.pow(2, 53)

    values = [
      0,
      1,
      1.0,
      -1.25,
      0.3,
      n + 1,
      n * 1.0,
      -n - 1,
      Integer.pow(2, 63) - 1,
      wide,
      -wide,
      1.1e301
    ]

    cases =
      for p <- [126, 127, 1023], sign <- [-1, 1], d <- [-1, 1] do
        x = sign * Integer.pow(2, p)
        [x + d, x * 1.0, x]
      end

    for scores <- [[wide, 1, 1.0], [wide, -0.0, 0.0], [wide, n + 1, n * 1.0] | cases],
        direction <- [:maximize, :minimize] do
      compare(run(Enum.map(scores, &%{s: &1}), direction), direction)
    end

    for direction <- [:maximize, :minimize], _ <- 1..150 do
      rows =
        for _ <- 1..3 do
          Map.new(1..:rand.uniform(8), fn i -> {"t#{i}", Enum.random(values)} end)
        end

      mask = for _ <- 1..3, do: Enum.random([true, false])
      compare(run(rows, direction, mask), direction)
    end
  end

  defp compare(report, direction) do
    rows = report["alternatives"]
    {expected, improvement} = RankingReference.rows(rows, direction)

    assert Enum.map(rows, fn r ->
             {r["id"], r["score"], r["score_delta_from_seed"], r["rank"], r["selected"],
              r["selection_explanation"]}
           end) === expected

    assert report["improvement_from_seed"] === improvement
  end

  test "a two-limb rounding tie preserves the winner across the exceptional boundary" do
    max = Integer.pow(2, 63) - 1
    huge = Integer.pow(2, 100)
    terms = %{a: max, b: max, c: max, d: max - 2045, e: 0.0}
    moves = [%{a: 36_893_488_147_419_103_232.0}, %{a: 0}]
    ordinary = run([terms | moves])
    exceptional = run([Map.merge(terms, %{f: huge, g: -huge}) | moves])
    assert ordinary["selected_id"] == exceptional["selected_id"]
    compare(ordinary, :maximize)
    compare(exceptional, :maximize)
  end

  test "large term batches and long common prefixes preserve sorted reduction" do
    for {n, length} <- [{300, 1}, {5, 2000}] do
      prefix = String.duplicate("a", length)
      terms = Map.new(1..n, fn i -> {prefix <> Integer.to_string(i), i / 7} end)
      compare(run([terms, terms, terms]), :maximize)
    end
  end

  test "callback sequence and failures stop at the original boundary" do
    rows = [%{a: 1}, %{a: 2}, %{a: 3}]
    run(rows)

    events = [
      {:score, 0},
      {:score, -1},
      {:score, 1},
      {:prepare, [1, 2, 3]},
      :mode,
      {:evaluate, 0},
      {:evaluate, 1},
      {:evaluate, 2},
      :limits,
      :assumptions,
      {:result, 1}
    ]

    assert Enum.reverse(Process.get(:events)) == events

    for {event, i} <- Enum.with_index(events, 1) do
      Process.put(:fail, event)
      assert_raise RuntimeError, "callback failed", fn -> run(rows) end
      assert Enum.reverse(Process.get(:events)) == Enum.take(events, i)
    end

    Process.put(:fail, {:score, -1})

    for invalid <- [nil, %{}, %{"a" => 1, a: 2}, %{"?" => 1}, %{a: nil}] do
      assert_raise ArgumentError, fn -> run([invalid | rows]) end
      assert Process.get(:events) == [{:score, 0}]
    end

    assert_raise ArithmeticError, fn -> run([%{a: 1.0e308, b: 1.0e308} | rows]) end
    assert Process.get(:events) == [{:score, 0}]
    Process.delete(:fail)
    assert_raise ArithmeticError, fn -> run([%{a: -1.0e308}, %{a: 1.0e308}, %{a: 1}]) end
    assert hd(Process.get(:events)) == {:evaluate, 2}
  end
end
