defmodule Orbital.Ccsds.Header do
  @moduledoc "Common Navigation Data Message header."
  defstruct version: "3.0",
            comments: [],
            classification: nil,
            creation_date: nil,
            originator: nil,
            message_id: nil,
            message_for: nil
end

defmodule Orbital.Ccsds.Covariance do
  @moduledoc "Cartesian covariance in CCSDS units, packed by lower-triangular rows."
  defstruct [:epoch, :cov_ref_frame, :values, units: %{}, comments: []]
end

defmodule Orbital.Ccsds.Segment do
  @moduledoc "An ODM segment. Field maps use the CCSDS keyword spelling and native units."
  defstruct metadata: %{},
            blocks: %{},
            comments: %{},
            samples: [],
            covariances: [],
            maneuvers: [],
            user_defined: []
end

defmodule Orbital.Ccsds.Frame do
  @moduledoc "Explicit centre and frame resolution. Realization-specific ITRF names and local frames retain their labels."
  alias Orbital.Foundation.Frame
  def resolve(frame, center, opts \\ [])
  def resolve("ICRF", "MOON", _), do: {:ok, Frame.moon_icrf()}
  def resolve("EME2000", "MOON", _), do: {:ok, Frame.moon_eme2000()}
  def resolve("MOON_PA440", "MOON", _), do: {:ok, Frame.moon_pa()}
  def resolve("MOON_ME", "MOON", _), do: {:ok, Frame.moon_me()}
  def resolve("ICRF", "SUN", _), do: {:ok, Frame.sun_icrf()}
  # SANA MOD_EARTH and TOD_EARTH specify IAU 1976 and 1980. A producer
  # using the short labels for modern axes must opt into that convention.
  def resolve(label, "EARTH", opts) when label in ["MOD", "TOD"] do
    case Keyword.get(opts, :convention, :iau_1976_1980) do
      :iau_2006_2000a -> {:ok, if(label == "MOD", do: Frame.mod(), else: Frame.tod())}
      :iau_1976_1980 -> {:ok, if(label == "MOD", do: Frame.mod_fk5(), else: Frame.tod_fk5())}
      _ -> {:error, :unresolved_frame}
    end
  end

  @earth [
    {"EME2000", Frame.earth_inertial_j2000()},
    {"GCRF", Frame.gcrf()},
    {"TEME", Frame.teme()},
    {"ITRF", Frame.itrf()},
    {"TDR", Frame.gtod_fk5()}
  ]
  for {label, frame} <-
        @earth ++
          [
            {"J2000", Frame.earth_inertial_j2000()},
            {"MOD_EARTH", Frame.mod_fk5()},
            {"TOD_EARTH", Frame.tod_fk5()},
            {"GTOD", Frame.gtod_fk5()},
            {"GRC", Frame.gtod_fk5()}
          ] do
    def resolve(unquote(label), "EARTH", _), do: {:ok, unquote(Macro.escape(frame))}
  end

  def resolve(_, _, _), do: {:error, :unresolved_frame}

  @doc "Canonical Earth label that resolves back to the supplied axes under the selected convention."
  def earth_label(frame, opts \\ [])

  for {label, frame} <- @earth do
    def earth_label(unquote(Macro.escape(frame)), _), do: {:ok, unquote(label)}
  end

  def earth_label(frame, opts) do
    Enum.find_value(["MOD", "TOD"], {:error, :unsupported_oem_frame}, fn label ->
      if resolve(label, "EARTH", opts) == {:ok, frame}, do: {:ok, label}
    end)
  end
end
