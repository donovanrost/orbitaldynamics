defmodule Orbital.MissionAnalysis.Path.IntervalIndex do
  @moduledoc """
  Index over proved path-rule intervals, and lookup of the proof covering one sample.

  A proof row carries a rule id, a time span, a fixed orientation, a spacecraft-position
  ball (`center_inertial_km`, `reach_km`) and the evidence a sample inside it receives.
  Proof producers (see `Orbital.MissionAnalysis.Screening.interval_proofs/4`)
  are supplied by the refinement's screening module; the path runner only consults the
  index.
  """
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.Vector3, as: V

  @doc "Groups proof rows by rule id into lookup tuples."
  def index(proofs, reference_field \\ "interval_proof_index") do
    proofs
    |> Enum.with_index()
    |> Enum.group_by(fn {p, _} -> p["rule_id"] end, fn {p, i} ->
      {p["starts_at_s"], p["ends_at_s"], List.to_tuple(p["quaternion_wxyz"]),
       List.to_tuple(p["center_inertial_km"]), p["reach_km"],
       %{"rule_id" => p["rule_id"], "status" => "supported", reference_field => i}}
    end)
  end

  @doc "The proof evidence for a sample inside one proved interval, or nil."
  def result(index, rule, state, point, scene) do
    t = Orbital.Foundation.Epoch.to_seconds(state.epoch)

    with intervals when is_list(intervals) <- index[rule],
         {_, _, _, _, _, result} <-
           Enum.find(intervals, fn {a, b, q, center, reach, _} ->
             a <= t and t <= b and q === point.quaternion and
               V.norm(V.subtract(state.position_km, center)) <= reach
           end),
         {:ok, _} <- SphericalScene.environment_at(scene, state) do
      result
    else
      _ -> nil
    end
  end
end
