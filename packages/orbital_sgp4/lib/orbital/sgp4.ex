defmodule Orbital.Sgp4 do
  @moduledoc """
  Vallado SGP4/SDP4 for typed TLE and OMM elements. The native state is TEME of date,
  in km and km/s. WGS-72 and improved mode reproduce the published verification set.
  In the July 2020 implementation AFSPC mode changes node wrapping in the low-inclination
  deep-space branch. CelesTrak recommends AFSPC and WGS-72 for JSPOC compatibility.

  Offsets count calendar UTC minutes, with 86400 seconds per day. The ±2,000,000-minute
  limit covers the long verification arc, bounds a resonant call to 2778 integration
  steps and keeps each 720-minute integration increment exactly representable.
  """
  alias Orbital.OrbitData.Sgp4Elements
  alias Orbital.Foundation.{Epoch, Frame, StateVector}
  alias Orbital.Astro.{FrameTransform, Scenario}
  alias Orbital.Sgp4.Error
  alias Orbital.Sgp4.Native.V2, as: Native

  defstruct [
    :handle,
    :elements,
    :gravity,
    :mode,
    :epoch_days,
    :diagnostics,
    :epoch_status,
    :build
  ]

  @rad :math.pi() / 180.0
  @xpdotp 1440.0 / (2.0 * :math.pi())
  @gravity %{wgs72old: 0, wgs72: 1, wgs84: 2}
  @mode %{afspc: ?a, improved: ?i}

  @doc "Prepare an immutable element set once for independent scalar or batch queries."
  def init(elements, opts \\ [])

  def init(%Sgp4Elements{} = e, opts) when is_list(opts) do
    with {:ok, options, {gravity, mode}} <- init_options(opts),
         :ok <- validate(e) do
      utc = Epoch.to_seconds(e.epoch) * 1.0
      days = initialization_days(utc)

      shape = {days, e.bstar * 1.0, e.eccentricity * 1.0, e.mean_motion_rev_per_day / @xpdotp}

      angles =
        {e.argument_of_perigee_deg * @rad, e.inclination_deg * @rad, e.mean_anomaly_deg * @rad,
         e.raan_deg * @rad}

      case Native.init(gravity, mode, {e.epoch.seconds, e.epoch.femtoseconds}, shape, angles) do
        {:ok, handle, diagnostics, epoch_status} ->
          {:ok,
           %__MODULE__{
             handle: handle,
             elements: e,
             gravity: options[:gravity],
             mode: options[:mode],
             build: build_info(),
             epoch_days: days,
             epoch_status: epoch_status,
             diagnostics: diagnostics
           }}

        {:error, code} ->
          Error.result(code, 0.0)
      end
    end
  rescue
    ArithmeticError -> Error.invalid(:invalid_elements)
    ArgumentError -> Error.invalid(:invalid_options)
  end

  def init(_, _), do: Error.invalid(:invalid_elements)

  @doc false
  def init_options(opts) when is_list(opts) do
    with {:ok, options} <- Keyword.validate(opts, gravity: :wgs72, mode: :improved),
         {:ok, gravity} <- option(@gravity, options[:gravity], :gravity),
         {:ok, mode} <- option(@mode, options[:mode], :mode) do
      {:ok, options, {gravity, mode}}
    else
      {:error, keys} when is_list(keys) -> Error.invalid({:invalid_options, keys})
      error -> error
    end
  rescue
    ArgumentError -> Error.invalid(:invalid_options)
  end

  def init_options(_), do: Error.invalid(:invalid_options)

  defp initialization_days(utc) do
    whole_days = floor(utc / 86400.0)
    fraction = (utc - whole_days * 86400) / 86400.0
    2_451_545.0 + whole_days + fraction - 2_433_281.5
  end

  defp option(map, value, key) do
    case Map.fetch(map, value) do
      {:ok, _} = ok -> ok
      :error -> Error.invalid({:invalid_option, key})
    end
  end

  defp validate(e) do
    cond do
      not Epoch.valid?(e.epoch) or e.epoch.scale != :utc or
        e.epoch.seconds not in -9_223_372_036_854_775_808..9_223_372_036_854_775_807 or
          e.frame != Frame.teme() ->
        Error.invalid(:invalid_epoch_or_frame)

      e.ephemeris_type not in [0, 2] ->
        Error.invalid(:unsupported_ephemeris_type)

      !is_number(e.eccentricity) or e.eccentricity < 0 or e.eccentricity >= 1 ->
        Error.result(1, 0.0)

      !is_number(e.mean_motion_rev_per_day) or e.mean_motion_rev_per_day <= 0 ->
        Error.result(2, 0.0)

      !angle?(e.inclination_deg, 180) or
          !Enum.all?(
            [e.argument_of_perigee_deg, e.mean_anomaly_deg, e.raan_deg],
            &angle?(&1, 360)
          ) ->
        Error.invalid(:invalid_angles)

      !is_number(e.bstar) or
          !Enum.all?(
            [e.mean_motion_dot_over_2, e.mean_motion_ddot_over_6],
            &(is_nil(&1) or is_number(&1))
          ) ->
        Error.invalid(:invalid_drag_terms)

      true ->
        :ok
    end
  end

  defp angle?(x, max), do: is_number(x) and x >= 0 and x <= max

  @doc "Evaluate TEME position and velocity at a signed minute offset."
  def propagate(%__MODULE__{handle: handle, diagnostics: {_, _, _, resonance, _}}, minutes)
      when is_number(minutes) and abs(minutes) <= 2_000_000 do
    result =
      if resonance != 0 and abs(minutes) > 14_400,
        do: Native.propagate_dirty(handle, minutes * 1.0),
        else: Native.propagate(handle, minutes * 1.0)

    case result do
      {:ok, _} = ok -> ok
      {:error, code} -> Error.result(code, minutes)
    end
  end

  def propagate(%__MODULE__{}, minutes) when is_number(minutes), do: Error.result(255, minutes)
  def propagate(_, _), do: Error.invalid(:invalid_query)

  def state_at(model, epoch, opts \\ []) do
    with {:ok, utc} <- Epoch.convert(epoch, :utc, Keyword.take(opts, [:ut1_utc, :leap_seconds])),
         {:ok, {r, v}} <-
           propagate(
             model,
             Epoch.diff(utc, model.elements.epoch) / 60
           ) do
      target = Keyword.get(opts, :frame, Frame.teme())

      if target == Frame.teme() do
        {:ok, StateVector.new!(r, v, utc, target)}
      else
        with {:ok, rotation} <- FrameTransform.prepare(Frame.teme(), target, utc, opts[:policy]) do
          {pos, vel} = FrameTransform.apply(rotation, r, v)
          {:ok, StateVector.new!(pos, vel, utc, target)}
        end
      end
    end
  end

  def scenario(id, spacecraft, elements, opts) do
    with {:ok, model} <- init(elements, Keyword.take(opts, [:gravity, :mode])),
         {:ok, initial} <- state_at(model, elements.epoch) do
      settings =
        Map.new(Keyword.take(opts, [:gravity, :mode]), fn {key, value} ->
          {Atom.to_string(key), Atom.to_string(value)}
        end)

      opts =
        if settings == %{},
          do: opts,
          else:
            Keyword.update(opts, :metadata, %{"sgp4" => settings}, &Map.put(&1, "sgp4", settings))

      {:ok, Scenario.new!(id, spacecraft, initial, Keyword.put(opts, :mean_elements, elements))}
    end
  end

  defdelegate build_info(), to: Native
end
