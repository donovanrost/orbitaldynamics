defmodule OrbitalWorkbench.Catalog.Kinds.ImagingCamera do
  @behaviour OrbitalWorkbench.Catalog.Kind
  import OrbitalWorkbench.Catalog.Kind, only: [field: 6, field: 5]

  def id, do: "imaging_camera"
  def label, do: "Imaging camera"
  def group, do: "Payload"
  def default_placement, do: nil

  def fields,
    do: [
      field("field_of_view_deg", "Field of view", "°", 0.001, 120),
      field("pixels_across", "Pixels across", "px", 1, 1.0e6),
      field("max_off_nadir_deg", "Max off-nadir", "°", 0, 89),
      field("max_tracking_rate_deg_s", "Max tracking rate", "°/s", 0.001, 100),
      field("mass_kg", "Mass", "kg", 0, 1.0e4),
      field("spectral_bands", "Spectral bands", "count", 1, 1000, used: false),
      field("data_rate_mbps", "Data rate", "Mbit/s", 0, 1.0e5, used: false)
    ]

  def model,
    do: %{
      "library_model" => "imaging",
      "record" => nil,
      "summary" =>
        "Ground sample distance from field of view and pixels, off-nadir and tracking limits, target lighting.",
      "ignores" => "Optics MTF, spectral response and data volume."
    }
end
