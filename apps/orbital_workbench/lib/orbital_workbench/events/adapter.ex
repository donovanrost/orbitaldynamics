defmodule OrbitalWorkbench.Events.Adapter do
  @moduledoc """
  One source of events. `type/0` returns the catalog entry:

    * `"id"`, `"label"`, `"description"`
    * `"shape"`: `"interval"` or `"instant"`
    * `"subject"`: `"asset"`, `"asset_station"`, `"asset_target"`, `"target"`, `"request"` or `"mission"`
    * `"category"`: `"environment"`, `"geometry"`, `"orbit"`, `"communications"` or `"operations"`
    * `"source"`: `"computed"` (engine detector) or `"declared"` (study inputs)
    * `"color"`: a palette name the client maps to a theme token
    * `"display"`: how the timeline places it — `"condition"` (a state of the subject, tinted
      behind its row), `"lane"` (bars in the subject's shared events lane) or `"marker"` (on the
      row's baseline). Optional: instants default to markers, environment intervals to
      conditions, other intervals to the lane.
    * `"limits"`: known limits of the detector, as strings
    * optional `"roles"`, e.g. `%{"orbit_counter" => "northbound"}`
  """

  @type context :: %{prepared: map(), inputs: map(), epoch_s: number()}

  @callback type() :: map()
  @callback applies?(context) :: boolean()
  @callback events(context) :: {:ok, [map()]} | {:error, term()}
end
