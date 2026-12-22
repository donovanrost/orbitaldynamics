defmodule OrbitalWorkbench.Events.Eclipse do
  @moduledoc "Earth-shadow intervals per spacecraft, from the library's eclipse search with the checked-in sun ephemeris."
  @behaviour OrbitalWorkbench.Events.Adapter
  alias OrbitalWorkbench.Events
  alias Orbital.Events.Events.Products
  alias Orbital.Astro.Environment.SourceBoundProvider, as: Provider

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
        Events.limits(Products.capabilities(:finite_sun_spherical_occultation).known_limits)
    }
  end

  @impl true
  def applies?(%{prepared: prepared}), do: prepared.assets != []

  @impl true
  def events(%{prepared: prepared}) do
    with {:ok, table} <- Provider.load(Provider.checked_in_options()),
         {:ok, sun} <- Orbital.Astro.Environment.TabulatedSun.prepare(table) do
      Enum.reduce_while(prepared.assets, {:ok, []}, fn asset, {:ok, acc} ->
        case Orbital.Events.Events.Products.eclipse(asset.trajectory, sun: sun) do
          {:ok, intervals} ->
            events =
              Enum.map(intervals, fn e ->
                Events.event("eclipse", %{
                  "asset" => asset.id,
                  "start" => Orbital.Foundation.Epoch.to_seconds(e.starts_at),
                  "end" => Orbital.Foundation.Epoch.to_seconds(e.ends_at),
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
end
