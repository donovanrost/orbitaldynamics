defmodule OrbitalWorkbench.Catalog.Kinds.IlluminationMirror do
  @behaviour OrbitalWorkbench.Catalog.Kind
  import OrbitalWorkbench.Catalog.Kind, only: [field: 6, field: 5]

  def id, do: "illumination_mirror"
  def label, do: "Illumination mirror"
  def group, do: "Payload"
  def default_placement, do: nil

  def fields,
    do: [
      field("mirror_area_m2", "Reflective area", "m²", 1, 1.0e5),
      field("mirror_max_dimension_m", "Max dimension", "m", 0.1, 1000),
      field("reflectivity", "Reflectivity", "fraction", 0.01, 1),
      field("max_mirror_incidence_deg", "Max incidence", "°", 1, 89),
      field("max_tracking_rate_deg_s", "Max tracking rate", "°/s", 0.001, 100),
      field("mass_kg", "Mass", "kg", 0, 1.0e5),
      field("surface_figure_error_mrad", "Surface figure error", "mrad", 0, 100, used: false)
    ]

  def model,
    do: %{
      "library_model" => "illumination",
      "record" => nil,
      "summary" =>
        "Ideal flat mirror: specular geometry, incidence and tracking limits, nominal irradiance from the solar disc.",
      "ignores" => "Surface figure, achieved attitude and delivered spot quality."
    }
end
