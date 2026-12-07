defmodule Orbital.Replanning.HandoffManifest.RowChecks do
  @moduledoc """
  Row-content checks of `scheduler_handoff_manifest.v2` that need the source-report and timeline
  row contracts of this package and the packages above orbital_review. Registered under
  `:handoff_row_checks` in `mix.exs`; see `Orbital.Review.HandoffManifest.RowCheck`.
  """

  @behaviour Orbital.Review.HandoffManifest.RowCheck

  alias Orbital.Replanning.Contracts.SchedulerHandoffRowContracts

  @impl true
  def validate_row(issues, path, row) do
    capability = Orbital.Review.HandoffManifest.capability()

    issues
    |> SchedulerHandoffRowContracts.validate_import_station_and_target_fields(
      path,
      row,
      capability
    )
    |> SchedulerHandoffRowContracts.validate_source_context_fields(path, row)
    |> SchedulerHandoffRowContracts.validate_handoff_and_timeline_source_fields(path, row)
  end
end
