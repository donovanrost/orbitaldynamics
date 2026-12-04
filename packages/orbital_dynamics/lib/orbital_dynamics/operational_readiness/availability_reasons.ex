defmodule OrbitalDynamics.OperationalReadiness.AvailabilityReasons do
  @moduledoc """
  Reasons a contact or activity was suppressed because a resource was unavailable.

  Station availability reasons come from the ground network (a station at zero or
  insufficient reduced capacity, reserved, or down); unavailable resource reasons
  come from the spacecraft (antenna, payload or the whole spacecraft unavailable).
  Readiness gates and the quality gate count and route the two families separately.
  """

  @station_availability ~w(
    ground_station_capacity_zero
    ground_station_reduced_capacity_insufficient
    ground_station_reserved
    ground_station_unavailable
  )

  @unavailable_resource ~w(
    antenna_unavailable
    payload_unavailable
    spacecraft_degraded_payload_unavailable
    spacecraft_unavailable
  )

  @doc "Ground station availability reasons."
  def station_availability, do: @station_availability

  @doc "Spacecraft resource unavailability reasons."
  def unavailable_resource, do: @unavailable_resource
end
