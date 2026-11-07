defmodule OrbitalWorkbench.Events.CommandContacts do
  @moduledoc "Command uplink contacts declared in an operations study's planning inputs. Not computed from geometry."
  @behaviour OrbitalWorkbench.Events.Adapter
  alias OrbitalWorkbench.Events

  @impl true
  def type do
    %{
      "id" => "command_contact",
      "label" => "Command contact",
      "description" => "Declared window for uplinking commands through a ground station",
      "shape" => "interval",
      "subject" => "asset_station",
      "category" => "communications",
      "source" => "declared",
      "color" => "comm",
      "display" => "lane",
      "limits" => ["declared_in_study_inputs", "not_derived_from_geometry"]
    }
  end

  @impl true
  def applies?(%{inputs: inputs}), do: contacts(inputs) != []

  @impl true
  def events(%{inputs: inputs}) do
    requirements =
      get_in(inputs, ["planning", "scheduling", "command_delivery", "requirements"]) || []

    {:ok,
     for c <- contacts(inputs) do
       Events.event("command_contact", %{
         "asset" => c["scenario_id"],
         "station" => c["ground_station_id"],
         "start" => c["starts_at_s"],
         "end" => c["ends_at_s"],
         "attrs" => %{
           "id" => c["id"],
           "kind" => c["type"],
           "requests" =>
             for(r <- requirements, c["id"] in (r["contact_ids"] || []), do: r["request_id"])
         }
       })
     end}
  end

  defp contacts(inputs),
    do: get_in(inputs, ["planning", "scheduling", "command_delivery", "contacts"]) || []
end
