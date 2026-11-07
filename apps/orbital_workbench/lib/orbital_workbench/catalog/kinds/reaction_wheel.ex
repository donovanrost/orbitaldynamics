defmodule OrbitalWorkbench.Catalog.Kinds.ReactionWheel do
  @behaviour OrbitalWorkbench.Catalog.Kind
  import OrbitalWorkbench.Catalog.Kind, only: [field: 6, field: 5]

  def id, do: "reaction_wheel"
  def label, do: "Reaction wheel"
  def group, do: "Attitude"
  def default_placement, do: %{"axis" => [1, 0, 0]}

  def fields,
    do: [
      field("momentum_capacity_nms", "Momentum capacity", "N·m·s", 1.0e-5, 1.0e4),
      field("max_torque_nm", "Max torque", "N·m", 1.0e-6, 100),
      field("mass_kg", "Mass", "kg", 0, 1000),
      field("steady_power_w", "Steady-state power", "W", 0, 1000),
      field("peak_power_w", "Peak power", "W", 0, 5000, used: false),
      field("max_speed_rpm", "Max speed", "rpm", 0, 1.0e5, used: false),
      field("jitter_nm", "Torque noise", "N·m", 0, 1, used: false)
    ]

  def model,
    do: %{
      "library_model" => "reaction_wheels",
      "record" => nil,
      "summary" =>
        "Three orthogonal ideal wheels: signed momentum, motor torque limits and declared unloading torque, checked along the planned attitude.",
      "ignores" => "Friction, jitter, speed limits, and arrays other than three wheels."
    }
end
