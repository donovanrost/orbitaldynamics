defmodule Orbital.Optimization.FeasibilityBatchTest do
  use ExUnit.Case, async: true
  alias Orbital.Optimization.LocalSearch

  def prepare(owner, rows) do
    send(owner, {:prepare, Enum.map(rows, & &1["id"])})
    owner
  end

  def mode, do: "test"

  def evaluate_batch(rows, owner) do
    send(owner, {:batch, Enum.map(rows, & &1["id"])})
    []
  end

  test "a short batch cannot silently truncate ranked candidates" do
    assert_raise ArgumentError, ~r/one evaluation per alternative/, fn ->
      LocalSearch.explainable(%{x: 0}, fn _ -> %{score: 1} end,
        steps: %{x: 1},
        feasibility: {__MODULE__, self()}
      )
    end

    assert_received {:prepare, ids}
    assert length(ids) == 3
    assert_received {:batch, ^ids}
    refute_received {:batch, _}
  end
end
