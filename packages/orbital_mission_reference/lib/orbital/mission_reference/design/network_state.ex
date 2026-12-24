defmodule Orbital.MissionReference.Design.NetworkState do
  @moduledoc false
  alias Orbital.Foundation.Arguments

  def initial(c),
    do: %{
      "temperature_k" => Map.new(c["nodes"], &{&1["id"], &1["initial_temperature_k"]}),
      "heaters" => Map.new(c["heaters"], &{&1["id"], &1["initially_on"]})
    }

  def validate!(models, packet) do
    Arguments.fields!(packet, Enum.map(models, & &1["id"]), "thermal network states")

    for m <- models do
      x = packet[m["id"]]
      Arguments.fields!(x, ~w(temperature_k heaters), "thermal network state")

      for {field, values} <- initial(m["configuration"]) do
        Arguments.fields!(x[field], Map.keys(values), field)
      end

      for {_, v} <- x["temperature_k"],
          do: Arguments.number!(v, "node temperature", 1.0e-6, 1.0e12)

      unless Enum.all?(x["heaters"], fn {_, v} -> is_boolean(v) end),
        do: raise(ArgumentError, "heater latch must be boolean")
    end
  end

  def reset(row, a) do
    state = Map.fetch!(a["thermal_network_state"], row["id"])

    row
    |> update_in(["configuration", "nodes"], fn nodes ->
      Enum.map(
        nodes,
        &Map.put(&1, "initial_temperature_k", Map.fetch!(state["temperature_k"], &1["id"]))
      )
    end)
    |> update_in(["configuration", "heaters"], fn heaters ->
      Enum.map(heaters, &Map.put(&1, "initially_on", Map.fetch!(state["heaters"], &1["id"])))
    end)
  end
end
