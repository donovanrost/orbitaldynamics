defmodule Orbital.OrbitData.Sgp4Elements do
  @moduledoc """
  Earth-centered SGP4/SDP4 mean elements in TEME of date. The epoch is UTC.
  Angles are degrees, mean motion is the published Kozai value in rev/day, and
  B* is in inverse Earth radii. TEME of epoch is unsupported.

  The derivative fields carry the published Taylor coefficients in rev/day²
  and rev/day³. For SGP4 OMMs this follows producer practice and the worked
  example in CCSDS 502.0-B-3 Annex G, copying the numbers without rescaling
  (see the convention note in §4.2.4.7). SGP4 does not use either derivative.
  """
  alias Orbital.OrbitData.OmmElements
  alias Orbital.Foundation.Frame

  defstruct [
    :catalog_number,
    :international_designator,
    :object_name,
    :classification,
    :element_set_number,
    :revolution_number,
    :ephemeris_type,
    :epoch,
    :inclination_deg,
    :raan_deg,
    :eccentricity,
    :argument_of_perigee_deg,
    :mean_anomaly_deg,
    :mean_motion_rev_per_day,
    :bstar,
    :mean_motion_dot_over_2,
    :mean_motion_ddot_over_6,
    frame: Frame.teme()
  ]

  @typedoc """
  The name and international designator can be absent in the source. The
  element set number may be blank in a TLE or absent from an OMM. An OMM can
  also omit the revolution number or the published derivative coefficients.
  Optional values are preserved as `nil`; the CCSDS defaults for classification
  and ephemeris type are `"U"` and `0`.
  """
  @type t :: %__MODULE__{
          catalog_number: 0..999_999_999,
          international_designator: String.t() | nil,
          object_name: String.t() | nil,
          classification: String.t(),
          element_set_number: non_neg_integer() | nil,
          revolution_number: non_neg_integer() | nil,
          ephemeris_type: 0 | 2,
          epoch: Orbital.Foundation.Epoch.t(),
          inclination_deg: number(),
          raan_deg: number(),
          eccentricity: number(),
          argument_of_perigee_deg: number(),
          mean_anomaly_deg: number(),
          mean_motion_rev_per_day: number(),
          bstar: number(),
          mean_motion_dot_over_2: number() | nil,
          mean_motion_ddot_over_6: number() | nil,
          frame: Frame.t()
        }

  @doc "Reads one decoded OMM segment by zero-based index. UNKNOWN identifiers become nil."
  def from_omm(message, index \\ 0), do: OmmElements.read(message, index, __MODULE__, false)

  @doc "Builds an OMM for Omm.encode/2. Requires a caller-owned :header."
  def to_omm(%__MODULE__{} = elements, opts \\ []), do: OmmElements.build(elements, opts, false)
end
