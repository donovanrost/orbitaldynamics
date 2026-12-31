defmodule Orbital.Contacts.NetworkWorker do
  @moduledoc false
  alias Orbital.Contacts.{Network, NetworkCase}
  alias Orbital.Contacts.ContactPlanning.LinkCapacity

  def identity do
    native = :orbital_contacts |> :code.priv_dir() |> Path.join("network.so") |> File.read!()
    {Network.module_info(:md5), Network.Native.module_info(:md5), :crypto.hash(:sha256, native)}
  end

  def evaluate(input, release, hold \\ false) do
    {plan, flows} = NetworkCase.build(input)

    route = %{
      source_spacecraft_id: "a",
      relay_chain_spacecraft_ids: ["b"],
      ground_station_id: "g",
      ground_downlink_contact_id: "bg",
      release_s: release,
      bits: 4
    }

    summary = LinkCapacity.relay_data_path_summary([route], network: plan)

    if hold do
      Process.register(self(), :network_ready)

      receive do
        :continue -> :ok
      after
        10_000 -> raise "network replay stalled"
      end
    end

    %{
      summary: summary,
      timeline: Enum.to_list(Network.timeline(plan)),
      path: Network.path(plan, release, "a", ["g"]),
      delivery: Network.deliver(plan, flows)
    }
  end

  def resume, do: send(:network_ready, :continue)
end
