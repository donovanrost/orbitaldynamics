defmodule OrbitalWorkbench.Catalog.Kinds.SolarPanel do
  @behaviour OrbitalWorkbench.Catalog.Kind
  import OrbitalWorkbench.Catalog.Kind, only: [field: 6, field: 5]

  def id, do: "solar_panel"
  def label, do: "Solar panel"
  def group, do: "Power"
  def default_placement, do: %{"normal" => [0, 0, -1]}

  def fields,
    do: [
      field("area_m2", "Active area", "m²", 0.001, 1.0e4),
      field("cell_efficiency", "Cell efficiency", "fraction", 0.01, 0.6),
      field("conditioning_efficiency", "Power conditioning efficiency", "fraction", 0.5, 1,
        help: "One value for the whole array in the current model"
      ),
      field("mass_kg", "Mass", "kg", 0, 1.0e4),
      field("temp_coefficient_pct_c", "Temperature coefficient", "%/°C", -2, 2, used: false),
      field("degradation_pct_year", "Degradation", "%/year", 0, 50, used: false)
    ]

  def model,
    do: %{
      "library_model" => "battery.generation.solar_array",
      "record" => nil,
      "summary" =>
        "Fixed body-mounted panel: cosine incidence on its normal, point-Sun or finite-Sun shadowing.",
      "ignores" => "Cell temperature, degradation, I–V curve and deployment or tracking."
    }
end
