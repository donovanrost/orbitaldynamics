defmodule OrbitalDynamics.CampaignEvidence.ReviewServices do
  @moduledoc """
  The two review builders campaign evidence needs but does not own.

  Evidence sits below the review package, so it reaches them through this behaviour. The package
  that implements it lists the module under the `:campaign_evidence_review_services` application
  environment key of its own application (the same registration pattern as `:artifact_catalogs`
  and `:study_manifest_sections`); every loaded application is scanned and the first registered
  module is used.

    * `operational_readiness_report/1`: an `operational_readiness_report.v2` rebuilt from
      preserved review rows when no embedded report exists.
    * `timeline_feedback_report/3`: the reconciliation of planned and realized activities with
      the review package and scheduler handoff manifest built from it.
  """

  @env_key :campaign_evidence_review_services

  @callback operational_readiness_report(artifact :: map()) :: map()
  @callback timeline_feedback_report(
              planned_activities :: [map()],
              realized_activities :: [map()],
              opts :: keyword()
            ) :: map()

  @doc "Builds an operational readiness report through the registered implementation."
  @spec operational_readiness_report(map()) :: map()
  def operational_readiness_report(artifact),
    do: implementation!().operational_readiness_report(artifact)

  @doc "Builds a timeline feedback report through the registered implementation."
  @spec timeline_feedback_report([map()], [map()], keyword()) :: map()
  def timeline_feedback_report(planned_activities, realized_activities, opts \\ []),
    do: implementation!().timeline_feedback_report(planned_activities, realized_activities, opts)

  @doc "The registered implementation module, or `nil` when no loaded application registers one."
  @spec implementation() :: module() | nil
  def implementation do
    Application.loaded_applications()
    |> Enum.map(&elem(&1, 0))
    |> Enum.sort()
    |> Enum.flat_map(&Application.get_env(&1, @env_key, []))
    |> Enum.find(&Code.ensure_loaded?/1)
  end

  defp implementation! do
    implementation() ||
      raise ArgumentError,
            "no campaign evidence review services registered; list a module implementing " <>
              "#{inspect(__MODULE__)} under the #{inspect(@env_key)} application env key"
  end
end
