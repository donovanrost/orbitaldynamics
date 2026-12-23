defmodule Orbital.Astro.Environment.Atmosphere do
  @moduledoc """
  Prepared spatial atmosphere provider for Cartesian drag forces. A provider
  exposes its driver through `atmosphere_driver/0`. The driver prepares
  immutable indices and provenance once. Callbacks receive UTC seconds since
  J2000, geometric Sun and position in inertial J2000 kilometres, and both
  factors of the terrestrial rotation. A model can therefore derive apparent
  solar time or inertial solar and spacecraft right ascensions from one stage.
  Gradients are in kg/m³ per inertial kilometre.
  """
  alias Orbital.Astro.Environment.{
    AnalyticSun,
    BodyFrame,
    Ephemeris,
    EphemerisTime,
    StagePositions
  }

  alias Orbital.Astro.EarthOrientation.{Matrix, Timeline}
  alias Orbital.Foundation.{Epoch, Vector3}

  defstruct [
    :leap_seconds,
    :driver,
    :state,
    :description,
    :epoch,
    :orientation,
    :sun,
    :sun_slot,
    :restart,
    :rate
  ]

  defmodule Stage do
    @moduledoc "Time, orientation and solar geometry shared by the probes at one force stage."
    defstruct [:utc, :sun, :sun_fixed, :to_tirs, :from_tirs, :to_fixed, :omega, :inputs]
    @type t :: %__MODULE__{}
  end

  @doc """
  Returns the driver state and a description for trajectory assumptions.
  The description must contain only plain maps with atom or string keys,
  lists, finite numbers, binaries and atoms (including booleans and nil).
  """
  @callback prepare_inputs(keyword()) :: {:ok, term(), map()} | {:error, term()}
  @callback validate_inputs(term(), number(), number()) :: :ok | {:error, term()}
  @callback stage_inputs(term(), number()) :: {:ok, term()} | {:error, term()}
  @callback density(Stage.t(), Vector3.t()) :: number() | {:error, term()}
  @callback density_gradient(Stage.t(), Vector3.t()) :: {:ok, Vector3.t()} | {:error, term()}
  @callback evaluate(term(), Stage.t(), Vector3.t()) :: {:ok, number(), map()} | {:error, term()}
  @callback next_change(term(), number(), number()) :: number() | nil
  @callback partials_method() :: map()

  # The unrotated exponential preset uses the specialized spherical hot path.
  def driver({Orbital.Astro.Environment.ExponentialAtmosphereProvider = mod, opts})
      when is_list(opts) do
    if Keyword.has_key?(opts, :body_frame), do: mod
  end

  def driver({mod, _}) when is_atom(mod) do
    if Code.ensure_loaded?(mod) and function_exported?(mod, :atmosphere_driver, 0),
      do: mod.atmosphere_driver()
  end

  def driver(_), do: nil

  def prepare(driver, opts, epoch) do
    if Keyword.keyword?(opts) do
      {common, model_opts} =
        Keyword.split(opts, [:leap_seconds, :body_frame, :sun, :restart_at_weather_changes])

      with {:ok, state, description} <- driver.prepare_inputs(model_opts),
           restart when is_boolean(restart) <-
             Keyword.get(common, :restart_at_weather_changes, true),
           {:ok, sun} <-
             sun(
               Keyword.get(
                 common,
                 :sun,
                 if(driver == Orbital.Astro.Environment.ExponentialAtmosphereProvider,
                   do: nil,
                   else: %AnalyticSun{}
                 )
               )
             ),
           frame = Keyword.get(common, :body_frame, {:iers, Timeline.nominal()}),
           {:ok, frame} <- bind_frame(frame, common[:leap_seconds]),
           {:ok, orientation, binding} <- BodyFrame.prepare(frame, epoch) do
        rate =
          case orientation do
            {:uniform_rotation, _, _, omega} -> omega
            _ -> 7.292115e-5
          end

        metadata =
          Map.merge(description, %{
            sun: sun && sun.identity,
            orientation: binding,
            restart_at_weather_changes: restart
          })

        {:ok,
         %__MODULE__{
           driver: driver,
           state: state,
           description: metadata,
           epoch: epoch,
           leap_seconds: common[:leap_seconds],
           sun: sun,
           sun_slot: sun,
           orientation: orientation,
           rate: rate,
           restart: restart and Map.get(description, :time_varying_indices, true)
         }}
      else
        {:error, _} = error -> error
        _ -> {:error, :invalid_atmosphere_configuration}
      end
    else
      {:error, :invalid_atmosphere_configuration}
    end
  end

  defp sun(nil), do: {:ok, nil}

  defp sun(%{axes: :eci_j2000, target: 10, observer: 399} = s)
       when is_struct(s, AnalyticSun) or is_struct(s, Ephemeris), do: {:ok, s}

  defp sun(_), do: {:error, :invalid_atmosphere_sun}

  defp bind_frame(frame, nil), do: {:ok, frame}

  defp bind_frame({:iers, %Timeline{source: :nominal} = tl}, h),
    do: {:ok, {:iers, %{tl | leap_seconds: h}}}

  defp bind_frame({:iers, %Timeline{source: %{leap_seconds: other}}} = frame, h) do
    if Orbital.Foundation.LeapSeconds.dataset(other).sha256 == h.dataset.sha256,
      do: {:ok, frame},
      else: {:error, :leap_table_mismatch}
  end

  defp bind_frame(frame, _), do: {:ok, frame}
  defp time_options(p), do: Orbital.Foundation.LeapSeconds.options(p.leap_seconds)

  def next_change(p, t, limit) do
    with {:ok, a, b} <- break_interval(p, t, limit),
         next when is_number(next) <- p.driver.next_change(p.state, a, b),
         {:ok, e} <- Epoch.convert(Epoch.new!(next, :utc), p.epoch.scale, time_options(p)) do
      candidate = Epoch.to_seconds(e) * 1.0
      previous = EphemerisTime.previous_float(candidate)

      with {:ok, left} <- utc(p, previous),
           {:ok, right} <- utc(p, candidate) do
        cond do
          left >= next -> first_at_edge(p, next, candidate - 1, previous)
          right < next -> first_at_edge(p, next, candidate, candidate + 1)
          true -> candidate
        end
      end
    else
      _ -> nil
    end
  end

  # Backward queries include the limit and exclude the start. A rounded
  # conversion may map multiple integration times to the same UTC edge.
  defp break_interval(p, t, limit) when limit < t do
    with {:ok, a} <- utc(p, EphemerisTime.previous_float(t * 1.0)),
         {:ok, b} <- utc(p, EphemerisTime.previous_float(limit * 1.0)) do
      {:ok, EphemerisTime.next_float(a * 1.0), EphemerisTime.next_float(b * 1.0)}
    end
  end

  defp break_interval(p, t, limit) do
    with {:ok, a} <- utc(p, t), {:ok, b} <- utc(p, limit), do: {:ok, a, b}
  end

  # Locate the first representable integration time on the right of the UTC edge.
  # Bisection also handles conversions whose rounding spans several adjacent floats.
  defp first_at_edge(p, edge, lo, hi) do
    mid = lo + (hi - lo) / 2

    if mid == lo or mid == hi do
      hi
    else
      {:ok, seconds} = utc(p, mid)

      if seconds < edge,
        do: first_at_edge(p, edge, mid, hi),
        else: first_at_edge(p, edge, lo, mid)
    end
  end

  def validate_span(p, a, b) do
    with :ok <- EphemerisTime.continuous_span(p.epoch.scale, a, b, p.leap_seconds),
         :ok <- sun_span(p, a, b),
         {:ok, _} <- BodyFrame.at(p.orientation, a, nil),
         {:ok, _} <- BodyFrame.at(p.orientation, b, nil),
         {:ok, start} <- utc(p, a),
         {:ok, stop} <- utc(p, b),
         do: p.driver.validate_inputs(p.state, start, stop)
  end

  defp sun_span(%{sun: nil}, _, _), do: :ok

  defp sun_span(p, a, b) do
    with lo when is_number(lo) <- EphemerisTime.tdb(a, p.epoch.scale, p.leap_seconds),
         hi when is_number(hi) <- EphemerisTime.tdb(b, p.epoch.scale, p.leap_seconds) do
      if min(lo, hi) >= p.sun.lo and max(lo, hi) <= p.sun.hi,
        do: :ok,
        else: {:error, :outside_sun_coverage}
    end
  end

  defp utc(p, t) do
    epoch = Epoch.new!(t, p.epoch.scale)

    case Epoch.convert(epoch, :utc, time_options(p)) do
      {:ok, e} ->
        # Keep the civil slot when float rounding would cross its right boundary.
        t = Epoch.to_seconds(e)
        {:ok, if(t == e.seconds + 1, do: EphemerisTime.previous_float(t), else: t)}

      {:error, :unrepresentable_utc_leap_second} ->
        # The UTC scalar omits 23:59:60. Keep that SI second in the final
        # civil slot until the following midnight becomes representable.
        with {:ok, tai} <- Epoch.convert(epoch, :tai, time_options(p)),
             {:ok, preceding} <- Epoch.convert(Epoch.add(tai, -1), :utc, time_options(p)) do
          midnight = preceding.seconds + 1
          {:ok, EphemerisTime.previous_float(midnight * 1.0)}
        end

      error ->
        error
    end
  end

  @doc """
  Stage an unbound atmosphere with a supplied geocentric J2000 Sun position
  in km. The orientation and model inputs still use the requested epoch.
  """
  def stage_with_sun(%__MODULE__{sun: sun} = p, t, {x, y, z} = position)
      when not is_nil(sun) and is_number(x) and is_number(y) and is_number(z) do
    stage(%{p | sun_slot: 0}, t, {position})
  end

  def stage(p, t, shared) do
    with {:ok, seconds} <- utc(p, t),
         {:ok, inputs} <- p.driver.stage_inputs(p.state, seconds),
         {:ok, sun} <- position(p, t, shared),
         {:ok, {m, to, from, rate}} <- BodyFrame.at(p.orientation, t, shared) do
      {:ok,
       %Stage{
         utc: seconds,
         sun: sun,
         sun_fixed: sun && Matrix.rotate(m, sun),
         to_tirs: to,
         from_tirs: from,
         to_fixed: m,
         omega: Vector3.scale(elem(to, 2), rate),
         inputs: inputs
       }}
    end
  end

  defp position(%{sun: nil}, _, _), do: {:ok, nil}

  defp position(p, t, shared) do
    with tdb when is_number(tdb) or tdb == :prepared <-
           StagePositions.time(t, p.epoch.scale, shared, p.leap_seconds),
         {_, _, _} = sun <- StagePositions.position(p.sun_slot, tdb, shared),
         do: {:ok, sun}
  end
end
