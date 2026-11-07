defmodule OrbitalWorkbench.Catalog.Kinds.Battery do
  @behaviour OrbitalWorkbench.Catalog.Kind
  import OrbitalWorkbench.Catalog.Kind, only: [field: 6, field: 5]

  def id, do: "battery"
  def label, do: "Battery pack"
  def group, do: "Power"
  def default_placement, do: nil

  def fields,
    do: [
      field("capacity_wh", "Capacity", "Wh", 0.1, 1.0e6),
      field("max_depth_of_discharge", "Max depth of discharge", "fraction", 0.05, 1,
        help: "The model keeps (1 − DoD) of capacity as reserve"
      ),
      field("charge_efficiency", "Charge efficiency", "fraction", 0.5, 1),
      field("discharge_efficiency", "Discharge efficiency", "fraction", 0.5, 1),
      field("mass_kg", "Mass", "kg", 0, 1.0e4),
      field("nominal_voltage_v", "Nominal voltage", "V", 0, 1000, used: false),
      field("min_operating_temp_c", "Min operating temperature", "°C", -100, 100, used: false),
      field("max_operating_temp_c", "Max operating temperature", "°C", -100, 150, used: false),
      field("cycle_life", "Cycle life", "cycles", 0, 1.0e7, used: false)
    ]

  def model,
    do: %{
      "library_model" => "battery",
      "record" => "subsystem.power.battery.energy_storage.planning_grade",
      "summary" =>
        "Ideal energy store: charge and discharge efficiencies, a reserve floor and mode loads, fed by solar panels.",
      "ignores" => "Voltage, temperature dependence, ageing and internal resistance."
    }
end
