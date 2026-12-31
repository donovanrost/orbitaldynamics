defmodule Orbital.MissionAnalysis.SharedDemandCase do
  @moduledoc false
  @behaviour Orbital.MissionAnalysis.Model
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Trajectory}
  alias Orbital.MissionAnalysis.{Asset, Evaluation, Request}

  def id, do: "test.shared.demand"
  def capabilities, do: %{"id" => "shared"}
  def prepare(request, _, scene), do: {:ok, request.id, scene}

  def evaluate(_, _, _) do
    {:ok, Evaluation.new!([%{"id" => "available", "passed" => true}], %{"count" => 1})}
  end

  def inputs(count) do
    frame = Frame.new!(:toy_inertial, :toy, :toy_axes)

    states =
      for t <- 0..100//10,
          do: StateVector.new!({2000, 0, 0}, {0, 1, 0}, Epoch.new!(t, :tai), frame)

    trajectory = %Trajectory{scenario_id: "shared", states: states, assumptions: %{}}

    assets =
      for i <- 1..count,
          do: Asset.new!("sat-#{i}", trajectory, %{__MODULE__ => %{}}, %{"energy" => 10})

    requests =
      for id <- ~w(red blue) do
        Request.new!(id, __MODULE__, %{id: id},
          activity_type: "generic_activity",
          starts_at_s: 0,
          ends_at_s: 100,
          duration_s: 20,
          time_scale: :tai,
          value: 1,
          parameters: %{},
          resource_costs: %{"energy" => 2}
        )
      end

    shared = %{
      sites: %{
        "red" => %{"demand_s" => 30, "priority" => 2},
        "blue" => %{"demand_s" => 30, "priority" => 1}
      },
      site_change_s: 2,
      workers: 2
    }

    {assets, requests,
     [max_sample_gap_s: 10, asset_separation_s: 1, shared_demand: shared, discovery_workers: 2]}
  end

  def run({assets, requests, opts}, nodes) do
    Orbital.MissionAnalysis.run(assets, requests, %{}, Keyword.put(opts, :discovery_nodes, nodes))
  end

  def hold(input, observer) do
    {:ok, report} = run(input, [node()])

    send(
      observer,
      {:ready, node(), :crypto.hash(:sha256, :erlang.term_to_binary(report, [:deterministic]))}
    )

    receive do
      :deliver -> report
    end
  end
end
