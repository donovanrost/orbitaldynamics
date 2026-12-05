defmodule OrbitalWorkbench.Events.Eclipse do
  @moduledoc "Earth-shadow intervals per spacecraft, from the library's eclipse search with the checked-in sun ephemeris."
  @behaviour OrbitalWorkbench.Events.Adapter
  alias OrbitalWorkbench.Events
  alias OrbitalDynamics.Events.Products
  alias OrbitalDynamics.Environment.CampaignEnvironmentProvider, as: Provider

  @impl true
  def type do
    %{
      "id" => "eclipse",
      "label" => "Eclipse",
      "description" => "Spacecraft in Earth's shadow",
      "shape" => "interval",
      "subject" => "asset",
      "category" => "environment",
      "source" => "computed",
      "color" => "shadow",
      "display" => "condition",
      "limits" =>
        Events.limits(Products.capabilities(:cylindrical_central_body_shadow).known_limits)
    }
  end

  @impl true
  def applies?(%{prepared: prepared}), do: prepared.assets != []

  @impl true
  def events(%{prepared: prepared}) do
    sun = {Provider, Provider.checked_in_options()}

    Enum.reduce_while(prepared.assets, {:ok, []}, fn asset, {:ok, acc} ->
      case OrbitalDynamics.Events.Products.eclipse(asset.trajectory, sun_direction_provider: sun) do
        {:ok, intervals} ->
          events =
            Enum.map(intervals, fn e ->
              Events.event("eclipse", %{
                "asset" => asset.id,
                "start" => e.starts_at.seconds_since_j2000,
                "end" => e.ends_at.seconds_since_j2000,
                "uncertainty_s" => e.metadata[:event_time_tolerance_s]
              })
            end)

          {:cont, {:ok, acc ++ events}}

        {:error, reason} ->
          {:halt, {:error, {asset.id, reason}}}
      end
    end)
  end
end
