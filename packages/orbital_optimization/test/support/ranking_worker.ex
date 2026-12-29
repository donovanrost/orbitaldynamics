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
