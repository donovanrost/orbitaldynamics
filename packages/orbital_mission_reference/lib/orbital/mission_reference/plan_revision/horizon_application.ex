defmodule Orbital.MissionReference.PlanRevision.HorizonApplication do
  @moduledoc """
  Applies an explicit horizon extension to a plan revision's inputs: validates the extension
  request, builds the extended mission and study, and checks the saved coverage overlaps the
  parent's. Capturing the coverage itself is `Orbital.MissionReference.PlanRevision.HorizonExtension`.
  """
  alias Orbital.MissionReference.ReferenceResolution
  alias Orbital.Foundation.Arguments
  alias Orbital.MissionAnalysis.Support, as: S
  alias Orbital.MissionReference.PlanRevision.{Reference, HorizonExtension}

  def apply(inputs, _parent, nil), do: {:ok, inputs, nil}

  def apply(inputs, parent, extension) do
    try do
      S.fields!(
        extension,
        ~w(provider ends_at_s coverage_ends_at_s add_requests),
        "horizon extension"
      )

      old = parent["payload"]["inputs"]
      policy = old["study"]["rolling_horizon"]

      unless is_map(policy) and extension["provider"] == policy["provider"],
        do: raise(ArgumentError, "extension requires the saved explicit provider policy")

      stop =
        Arguments.number!(
          extension["ends_at_s"],
          "extended horizon end",
          old["study"]["horizon"]["ends_at_s"],
          1.0e12
        )

      coverage =
        Arguments.number!(
          extension["coverage_ends_at_s"],
          "extended trajectory end",
          old["mission"]["epoch_s"] + old["mission"]["duration_s"],
          1.0e12
        )

      unless stop > old["study"]["horizon"]["ends_at_s"],
        do: raise(ArgumentError, "extension must increase the horizon end")

      change = %{
        "revision_id" => "horizon_extension",
        "protect_request_ids" => [],
        "unavailable_asset_ids" => inputs["service_unavailable_asset_ids"],
        "add_requests" => extension["add_requests"],
        "scheduling" =>
          Map.take(
            inputs["study"]["scheduling"],
            ~w(strategy max_trials work_budget availability)
          )
      }

      Reference.validate_change!(change, inputs, parent["snapshot_id"])
      protected = get_in(inputs, ["study", "scheduling", "protected_activities"]) || []
      {mission, study} = Reference.updated_inputs(inputs, change, protected)
      mission = Map.put(mission, "duration_s", coverage - mission["epoch_s"])
      study = put_in(study, ["horizon", "ends_at_s"], stop)
      r = study["refinement"]

      {:ok, p} =
        ReferenceResolution.prepare(mission, study["resolution_level"],
          tracking_lookback_s: r["tracking_lookback_s"],
          time_tolerance_s: r["time_tolerance_s"],
          max_extra_evaluations: r["max_extra_evaluations"]
        )

      evidence = HorizonExtension.capture(mission, study, p)
      prior = parent["payload"]["report"]["trajectory_coverage"]

      unless overlap?(prior, evidence),
        do:
          raise(
            ArgumentError,
            "new trajectory/environment predictions disagree with saved overlap checkpoints"
          )

      {:ok, Map.merge(inputs, %{"mission" => mission, "study" => study}),
       %{
         "status" => "supported",
         "previous_coverage_ends_at_s" => prior["ends_at_s"],
         "coverage_ends_at_s" => coverage,
         "checked_epochs_per_asset" => length(hd(Map.values(prior["assets"]))),
         "position_tolerance_km" => 1.0e-8,
         "velocity_tolerance_km_s" => 1.0e-11,
         "scope" => "finite_saved_overlap_checkpoints"
       }}
    rescue
      e in [ArgumentError, MatchError, KeyError, BadMapError, FunctionClauseError] ->
        {:error, Exception.message(e)}
    end
  end

  defp overlap?(a, b) when is_map(a) and is_map(b) do
    Map.take(
      a,
      ~w(provider frame time_scale recipe_sha256 environment_identity sample_step_s starts_at_s)
    ) ==
      Map.take(
        b,
        ~w(provider frame time_scale recipe_sha256 environment_identity sample_step_s starts_at_s)
      ) and
      Enum.sort(Map.keys(a["assets"])) == Enum.sort(Map.keys(b["assets"])) and
      a["ends_at_s"] <= b["ends_at_s"] and
      Enum.take(b["environment_samples"], length(a["environment_samples"])) ==
        a["environment_samples"] and
      Enum.all?(a["assets"], fn {id, rows} ->
        Enum.zip(rows, Enum.take(b["assets"][id], length(rows)))
        |> Enum.all?(fn {x, y} ->
          x["epoch_s"] == y["epoch_s"] and
            near_vector?(x["position_km"], y["position_km"], 1.0e-8) and
            near_vector?(x["velocity_km_s"], y["velocity_km_s"], 1.0e-11)
        end)
      end)
  end

  defp overlap?(_, _), do: false

  defp near_vector?(a, b, tol),
    do:
      length(a) == 3 and length(b) == 3 and
        Enum.zip_with(a, b, &(abs(&1 - &2) <= tol)) |> Enum.all?()
end
