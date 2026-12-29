defmodule Orbital.Optimization.RankingWorker do
  @moduledoc false
  alias Orbital.Optimization.LocalSearch

  def identity do
    modules =
      for module <- [LocalSearch, LocalSearch.Native, Orbital.Optimization.Search.Local],
          do: module.module_info(:md5)

    native = :orbital_optimization |> :code.priv_dir() |> Path.join("ranking.so") |> File.read!()
    {modules, :erlang.md5(native), :erlang.system_info(:version), LocalSearch.Native.profile()}
  end

  def report(direction) do
    LocalSearch.explainable(
      %{x: 0},
      fn %{"x" => x} ->
        case x do
          0 -> %{a: 9_007_199_254_740_992.0}
          -1 -> %{a: 9_007_199_254_740_992, b: 1}
          1 -> %{a: 1.0e16, b: 1, c: -1.0e16}
        end
      end,
      steps: %{x: 1},
      objective_direction: direction
    )
  end

  def rounding do
    n = Integer.pow(2, 64)
    m = Integer.pow(2, 116)
    max = Integer.pow(2, 63) - 1

    limbs = LocalSearch.Native.profile() == :limbs64

    for {terms, expected} <- [
          {%{a: n + 2049, b: 0.0}, n + 4096},
          {%{a: m + max + 2, b: 0.0}, if(limbs, do: m, else: m + n)},
          {%{a: max, b: max, c: max, d: max - 2045, e: 0.0},
           if(limbs, do: 2 * n, else: 2 * n - 4096)}
        ] do
      result = LocalSearch.explainable(%{x: 0}, fn _ -> terms end, steps: %{x: 1})
      result["seed_score"] === expected * 1.0
    end
  end

  # Check actual VM arithmetic independently of the adapter's profile probe.
  def halfway do
    :rand.seed(:exsss, {37, 101, 43})

    for i <- 1..300 do
      exponent = if i <= 150, do: 63 + :rand.uniform(5), else: 63 + :rand.uniform(62)
      half = Integer.pow(2, exponent - 53)
      significand = Integer.pow(2, 52) + :rand.uniform(Integer.pow(2, 52)) - 1
      magnitude = (2 * significand + 1) * half + rem(i, 3) - 1
      x = if rem(i, 2) == 0, do: magnitude, else: -magnitude
      terms = if exponent <= 68, do: split(x), else: %{"a" => x}
      direction = if x > 0, do: :maximize, else: :minimize

      report =
        LocalSearch.explainable(
          %{x: 0},
          fn %{"x" => step} ->
            case step do
              0 -> %{"a" => 0.25}
              -1 -> terms
              1 -> Map.put(terms, "z", 0.0)
            end
          end,
          steps: %{x: 1},
          objective_direction: direction
        )

      rows = report["alternatives"]
      {expected, improvement} = Orbital.Optimization.RankingReference.rows(rows, direction)

      actual =
        Enum.map(rows, fn row ->
          {row["id"], row["score"], row["score_delta_from_seed"], row["rank"], row["selected"],
           row["selection_explanation"]}
        end)

      true = actual === expected
      true = report["improvement_from_seed"] === improvement
      true = report["selected_id"] === elem(hd(expected), 0)
      true = report["selected_score"] === elem(hd(expected), 1)
    end

    :ok
  end

  # Larger exponents would require exponentially many i64 contributions.
  # Those cases still exercise native mixed subtraction on the final score.
  defp split(x) do
    max = Integer.pow(2, 63) - 1
    part = if x > 0, do: max, else: -max

    Map.new(1..div(x, part), fn i -> {"a#{i}", part} end)
    |> Map.put("b", rem(x, part))
  end

  def invalid do
    LocalSearch.explainable(%{x: 0}, fn _ -> %{a: 1.0e308, b: 1.0e308} end, steps: %{x: 1})
  rescue
    e in ArithmeticError -> {:error, e.__struct__}
  end

  def hold do
    result = report(:maximize)
    Process.register(self(), :ranked_result)

    receive do
      :publish -> result
    after
      10_000 -> raise "publication timed out"
    end
  end
end
