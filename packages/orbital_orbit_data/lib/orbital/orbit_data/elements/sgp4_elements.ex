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
  alias Orbital.Ccsds.{Epoch, Omm, Segment}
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

  @doc "Reads a decoded OMM segment by zero-based index. OMM precision is retained up to Foundation.Epoch resolution."
  def from_omm(message, index \\ 0)

  def from_omm(%Omm{segments: segments}, index) when is_integer(index) and index >= 0 do
    case Enum.at(segments, index) do
      %Segment{} = segment -> read_segment(segment)
      _ -> {:error, :missing_segment}
    end
  end

  def from_omm(_, _), do: {:error, :invalid_segment}

  defp read_segment(%Segment{metadata: meta, blocks: blocks}) do
    mean = Map.get(blocks, :mean, %{})
    tle = Map.get(blocks, :tle, %{})
    type = Map.get(tle, "EPHEMERIS_TYPE", 0)

    with :ok <- allowed(meta, "MEAN_ELEMENT_THEORY", ~w(SGP4 SGP/SGP4)),
         :ok <- allowed(meta, "CENTER_NAME", ["EARTH"]),
         :ok <- allowed(meta, "REF_FRAME", ["TEME"]),
         :ok <- allowed(meta, "TIME_SYSTEM", ["UTC"]),
         :ok <- check(is_nil(meta["REF_FRAME_EPOCH"]), "REF_FRAME_EPOCH"),
         :ok <- check(type in [0, 2], "EPHEMERIS_TYPE"),
         :ok <-
           check(
             is_integer(tle["NORAD_CAT_ID"]) and tle["NORAD_CAT_ID"] in 0..999_999_999,
             "NORAD_CAT_ID"
           ),
         :ok <-
           check(
             is_number(mean["MEAN_MOTION"]) and mean["MEAN_MOTION"] > 0 and
               is_nil(mean["SEMI_MAJOR_AXIS"]),
             "MEAN_MOTION"
           ),
         :ok <- validate_mean(mean),
         :ok <- check(is_number(tle["BSTAR"]), "BSTAR"),
         :ok <- check(is_binary(mean["EPOCH"]), "EPOCH"),
         {:ok, epoch} <- Epoch.to_epoch(mean["EPOCH"], "UTC") do
      {:ok,
       %__MODULE__{
         catalog_number: tle["NORAD_CAT_ID"],
         international_designator: meta["OBJECT_ID"],
         object_name: meta["OBJECT_NAME"],
         classification: Map.get(tle, "CLASSIFICATION_TYPE", "U"),
         element_set_number: tle["ELEMENT_SET_NO"],
         revolution_number: tle["REV_AT_EPOCH"],
         ephemeris_type: type,
         epoch: epoch,
         inclination_deg: mean["INCLINATION"],
         raan_deg: mean["RA_OF_ASC_NODE"],
         eccentricity: mean["ECCENTRICITY"],
         argument_of_perigee_deg: mean["ARG_OF_PERICENTER"],
         mean_anomaly_deg: mean["MEAN_ANOMALY"],
         mean_motion_rev_per_day: mean["MEAN_MOTION"],
         bstar: tle["BSTAR"],
         mean_motion_dot_over_2: tle["MEAN_MOTION_DOT"],
         mean_motion_ddot_over_6: tle["MEAN_MOTION_DDOT"]
       }}
    end
  end

  defp validate_mean(mean) do
    Enum.reduce_while(
      [
        {"INCLINATION", 180},
        {"RA_OF_ASC_NODE", 360},
        {"ARG_OF_PERICENTER", 360},
        {"MEAN_ANOMALY", 360},
        {"ECCENTRICITY", 1}
      ],
      :ok,
      fn {key, max}, _ ->
        value = mean[key]

        if is_number(value) and value >= 0 and value <= max and
             (key != "ECCENTRICITY" or value < 1),
           do: {:cont, :ok},
           else: {:halt, {:error, {:invalid_field, key}}}
      end
    )
  end

  defp allowed(fields, key, values), do: check(fields[key] in values, key)
  defp check(true, _), do: :ok
  defp check(false, key), do: {:error, {:invalid_field, key}}
end
