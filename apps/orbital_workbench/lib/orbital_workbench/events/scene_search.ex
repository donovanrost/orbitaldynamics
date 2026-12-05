defmodule OrbitalWorkbench.Events.SceneSearch do
  @moduledoc """
  Windows where a margin computed from the mission's own scene geometry stays non-negative,
  found with the library's shared event search over a spacecraft trajectory. Using the same
  scene as mission analysis keeps these windows consistent with the planner's opportunities.
  """
  alias OrbitalDynamics.EventSearch
  alias OrbitalDynamics.EventSearch.{Function, Source}
  alias OrbitalDynamics.Events.Products
  alias OrbitalDynamics.SphericalScene

  @limits ~w(spherical_earth campaign_environment interpolated_state_source no_refraction)

  def limits, do: @limits

  @doc "Targets of a prepared mission's requests, each with the requests that use it."
  def targets(prepared) do
    prepared.requests
    |> Enum.filter(&match?(%OrbitalDynamics.SurfaceSite{}, &1.subject))
    |> Enum.group_by(& &1.subject.id)
    |> Enum.map(fn {_, [r | _] = requests} -> {r.subject, requests} end)
  end

  @doc "`margin` gets the scene geometry at each state and returns degrees; windows are where it is ≥ 0."
  def windows(trajectory, scene, target, id, margin) do
    f =
      Function.new!(
        id,
        fn state ->
          case SphericalScene.at(scene, state, target) do
            {:ok, geometry} -> {:ok, margin.(geometry), nil, %{}}
            {:error, reason} -> {:error, reason}
          end
        end,
        units: "deg",
        value_tolerance: 1.0e-9,
        condition: :nonnegative
      )

    source = Source.from_trajectory!(trajectory, interpolation: :cubic_hermite)

    with {:ok, report} <- EventSearch.run(source, [f], Products.controls(source, trajectory, [])) do
      if report["status"] == "complete_under_search_policy" do
        [result] = report["results"]

        {:ok,
         for w <- result["condition_windows"] do
           %{
             start: w["starts_at_s"],
             end: w["ends_at_s"],
             # Windows cut by the run's start or end are marked so the UI can say so.
             clipped: "scan_or_search_clip" in [w["start_kind"], w["end_kind"]]
           }
         end}
      else
        {:error, {:incomplete_event_search, report["status"]}}
      end
    end
  end
end
