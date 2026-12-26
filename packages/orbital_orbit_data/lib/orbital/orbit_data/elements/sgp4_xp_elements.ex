defmodule Orbital.OrbitData.Sgp4XpElements do
  @moduledoc """
  OMM 3.0 interchange only. SGP4-XP type 4 uses BTERM and AGOM in m²/kg.
  Other units match Sgp4Elements. Catalogs and SGP4 propagation exclude XP.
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
    :epoch,
    :inclination_deg,
    :raan_deg,
    :eccentricity,
    :argument_of_perigee_deg,
    :mean_anomaly_deg,
    :mean_motion_rev_per_day,
    :bterm,
    :agom,
    :mean_motion_dot_over_2,
    ephemeris_type: 4,
    frame: Frame.teme()
  ]

  @type t :: %__MODULE__{
          catalog_number: 0..999_999_999,
          international_designator: String.t() | nil,
          object_name: String.t() | nil,
          classification: String.t(),
          element_set_number: non_neg_integer() | nil,
          revolution_number: non_neg_integer() | nil,
          ephemeris_type: 4,
          epoch: Orbital.Foundation.Epoch.t(),
          inclination_deg: number(),
          raan_deg: number(),
          eccentricity: number(),
          argument_of_perigee_deg: number(),
          mean_anomaly_deg: number(),
          mean_motion_rev_per_day: number(),
          bterm: number(),
          agom: number(),
          mean_motion_dot_over_2: number() | nil,
          frame: Frame.t()
        }

  @doc "Reads one decoded OMM segment by zero-based index. UNKNOWN identifiers become nil."
  def from_omm(message, index \\ 0), do: OmmElements.read(message, index, __MODULE__, true)

  @doc "Builds an OMM for Omm.encode/2. Requires a caller-owned :header."
  def to_omm(%__MODULE__{} = elements, opts \\ []), do: OmmElements.build(elements, opts, true)
end
