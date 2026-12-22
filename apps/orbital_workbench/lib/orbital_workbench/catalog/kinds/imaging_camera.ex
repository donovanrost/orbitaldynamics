defmodule OrbitalWorkbench.Catalog.Kinds.ImagingCamera do
  @behaviour OrbitalWorkbench.Catalog.Kind
  import OrbitalWorkbench.Catalog.Kind, only: [field: 6, field: 5]

  def id, do: "imaging_camera"
  def label, do: "Imaging camera"
  def group, do: "Payload"
  def default_placement, do: nil

  def fields,
    do: [
      field("focal_length_m", "Focal length", "m", 1.0e-6, 10000),
      field("pixel_pitch_m", "Pixel pitch", "m", 1.0e-9, 0.01),
      field("columns", "Detector columns", "px", 1, 1.0e6),
      field("rows", "Detector rows", "px", 1, 1.0e6),
      field("bits_per_sample", "Sample depth", "bit", 1, 64),
      field("compression_ratio", "Compression ratio", "ratio", 1, 1.0e6),
      field("idle_power_w", "Idle power", "W", 0, 1.0e9),
      field("imaging_power_w", "Imaging power", "W", 0, 1.0e9),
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
      "summary" => "Frame sampling, swath, daylight, pointing limits, power and data volume.",
      "ignores" => "Optical MTF, spectral response and smear."
    }
end
