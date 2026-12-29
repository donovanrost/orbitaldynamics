defmodule Orbital.Contacts.CapacityCase do
  @moduledoc false

  def ground(count) do
    stations = for i <- 1..count, do: "station_#{i}"

    contacts =
      for station <- stations,
          {name, start, stop, score} <- [
            {"primary", 100, 160, 10},
            {"secondary", 110, 150, 8},
            {"overflow", 120, 155, 8}
          ] do
        %{
          id: "#{station}_#{name}",
          type: :downlink,
          scenario_id: :leo_1,
          ground_station_id: station,
          spacecraft_id: "#{station}_sat",
          starts_at_s: start * 1.0,
          ends_at_s: stop * 1.0,
          score: score * 1.0,
          required_capacity_fraction: 0.25
        }
      end

    network =
      for station <- stations do
        %{
          id: "#{station}_calendar",
          ground_station_id: station,
          status: :available,
          availability: :reduced_capacity,
          starts_at_s: 90.0,
          ends_at_s: 170.0,
          capacity_fraction: 0.5,
          provenance: %{
            source: :station_calendar_provider,
            provider_id: :ops_calendar,
            trust_boundary: :operator_declared_station_calendar
          }
        }
      end

    {contacts, network}
  end
end

defmodule Orbital.Contacts.CapacityWorker do
  @moduledoc false
  alias Orbital.Contacts.ContactPlanning.ContactAllocation
  alias ContactAllocation.CapacityPacking

  def identity do
    modules =
      for module <- [ContactAllocation, CapacityPacking, CapacityPacking.Native],
          do: module.module_info(:md5)

    native = :orbital_contacts |> :code.priv_dir() |> Path.join("capacity.so") |> File.read!()
    {modules, :erlang.md5(native)}
  end

  def invalid do
    CapacityPacking.Native.pack([{[{"x", 0.5, 1.5}], ["x"], []}], nil)
  rescue
    e in ArgumentError -> {:error, e.__struct__}
  end

  # Hold the completed result before publication so worker loss is reproducible.
  def hold(contacts, network) do
    report = ContactAllocation.report(contacts, network)
    Process.register(self(), :packing_result)

    receive do
      :publish -> report
    after
      10_000 -> raise "publication timed out"
    end
  end

  def publish, do: send(:packing_result, :publish)
end
