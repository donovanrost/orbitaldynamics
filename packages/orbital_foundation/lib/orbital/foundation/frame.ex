defmodule Orbital.Foundation.Frame do
  @moduledoc """
  Reference frame metadata for state vectors.

  Frames are carried explicitly so force models cannot accidentally combine
  incompatible states. The built-in Earth labels identify J2000 inertial and
  provider-defined Earth-fixed states; transforming between them remains an
  explicit opt-in operation through `Orbital.Astro.FrameTransform`.
  """

  @enforce_keys [:name, :center, :orientation]
  defstruct [:name, :center, :orientation]

  @type t :: %__MODULE__{
          name: atom(),
          center: atom(),
          orientation: atom()
        }

  @doc """
  Creates reference-frame metadata.
  """
  def new!(name, center, orientation) do
    cond do
      not is_atom(name) ->
        raise ArgumentError, "frame name must be an atom"

      not is_atom(center) ->
        raise ArgumentError, "frame center must be an atom"

      not is_atom(orientation) ->
        raise ArgumentError, "frame orientation must be an atom"

      true ->
        %__MODULE__{name: name, center: center, orientation: orientation}
    end
  end

  @doc """
  Earth-centered inertial frame aligned with the conventional J2000 axes.
  """
  def earth_inertial_j2000 do
    new!(:eci_j2000, :earth, :j2000)
  end

  @doc "Geocentric Celestial Reference Frame."
  def gcrf, do: new!(:gcrf, :earth, :gcrs)

  @doc "Mean equator and equinox of date (nominal IAU 2006)."
  def mod, do: new!(:mod, :earth, :mod_iau2006)

  @doc "True equator and equinox of date (nominal IAU 2006/2000A)."
  def tod, do: new!(:tod, :earth, :tod_iau2006_2000a)

  @doc "Mean equator and equinox of date, IAU 1976."
  def mod_fk5, do: new!(:mod_fk5, :earth, :mod_iau1976)

  @doc "True equator and equinox of date, IAU 1976/1980."
  def tod_fk5, do: new!(:tod_fk5, :earth, :tod_iau1976_1980)

  @doc "Greenwich true of date (pseudo-Earth-fixed), before polar motion."
  def gtod_fk5, do: new!(:gtod_fk5, :earth, :gtod_iau1982_1994)

  @doc "True equator, mean equinox of date (Vallado GMST82 convention)."
  def teme, do: new!(:teme, :earth, :teme_vallado)

  @doc "International Terrestrial Reference Frame selected by the supplied EOP."
  def itrf, do: new!(:itrf, :earth, :itrs)

  @doc """
  Earth-centered, provider-defined body-fixed frame.

  The label does not select an Earth-rotation provider or perform a transform.
  """
  def earth_fixed do
    new!(:earth_body_fixed, :earth, :body_fixed)
  end

  @doc "Geometric lunar centre with ICRF axes."
  def moon_icrf, do: new!(:moon_icrf, :moon, :icrf)
  def moon_eme2000, do: new!(:moon_eme2000, :moon, :j2000)
  def moon_pa, do: new!(:moon_pa, :moon, :moon_pa)
  def moon_me, do: new!(:moon_me, :moon, :moon_me)
  def iau_moon, do: new!(:iau_moon, :moon, :iau_moon)
  def emb_icrf, do: new!(:emb_icrf, :earth_moon_barycenter, :icrf)
  def emb_eme2000, do: new!(:emb_eme2000, :earth_moon_barycenter, :j2000)
  def sun_icrf, do: new!(:sun_icrf, :sun, :icrf)
  def ssb_icrf, do: new!(:ssb_icrf, :ssb, :icrf)

  @doc "Dimensional synodic frame, x from Earth to Moon and z along orbital angular momentum."
  def earth_moon_rotating(center \\ :earth_moon_barycenter)

  def earth_moon_rotating(:earth_moon_barycenter),
    do: new!(:earth_moon_rotating_emb, :earth_moon_barycenter, :earth_moon_rotating)

  def earth_moon_rotating(:earth),
    do: new!(:earth_moon_rotating_earth, :earth, :earth_moon_rotating)

  def earth_moon_rotating(:moon), do: new!(:earth_moon_rotating_moon, :moon, :earth_moon_rotating)

  @doc """
  Returns true when two frames are the same explicit frame label.
  """
  def compatible?(%__MODULE__{} = left, %__MODULE__{} = right) do
    left.name == right.name and left.center == right.center and
      left.orientation == right.orientation
  end

  def compatible?(_left, _right), do: false

  @doc """
  Returns true when a frame is centered on the supplied central body.
  """
  def compatible_with_central_body?(%__MODULE__{} = frame, %{name: body_name})
      when is_atom(body_name),
      do: frame.center == body_name

  def compatible_with_central_body?(_frame, _central_body), do: false
end
