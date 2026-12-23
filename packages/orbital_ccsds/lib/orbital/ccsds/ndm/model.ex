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
  def resolve("EME2000", "EARTH", _), do: {:ok, Frame.earth_inertial_j2000()}
  def resolve("GCRF", "EARTH", _), do: {:ok, Frame.gcrf()}
  def resolve("TEME", "EARTH", _), do: {:ok, Frame.teme()}
  def resolve("ITRF", "EARTH", _), do: {:ok, Frame.itrf()}

  def resolve(frame, "EARTH", opts) when frame in ["MOD", "TOD"] do
    if opts[:convention] == :iau_2006_2000a,
      do: {:ok, if(frame == "MOD", do: Frame.mod(), else: Frame.tod())},
      else: {:error, :ambiguous_frame}
  end

  def resolve(_, _, _), do: {:error, :unresolved_frame}
end
