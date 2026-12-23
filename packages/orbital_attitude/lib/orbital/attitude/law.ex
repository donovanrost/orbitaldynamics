defmodule Orbital.Attitude.Law do
  @moduledoc """
  A body-to-inertial law. Source data is supplied separately at each epoch.
  A mount maps body coordinates into the payload whose +Z and +X axes define
  pointing and roll. Spatial rates and accelerations use degrees/s and degrees/s².

  The `source:` keyword declares derivative capabilities for `orbit` (velocity,
  acceleration or jerk), `targets` (velocity or acceleration) and `environment`
  (none, rates or accelerations). Names are atoms. Orbit and targets default
  to velocity. Fixed and cached environments supply second derivatives,
  other providers default to none. Velocity-referenced roll needs jerk for
  angular acceleration. The minimum order over the two directions determines
  whether a profile needs a finite-difference step.
  """
  alias Orbital.Foundation.{Arguments, Frame, Quaternion, StateVector}
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Astro.SphericalScene
  alias Orbital.Astro.Environment.{CachedEnvironment, FixedEnvironment}
  alias Orbital.Attitude.Native
  @zero {0.0, 0.0, 0.0}
  @identity {1.0, 0.0, 0.0, 0.0}
  defstruct [:provider, :primary, :secondary, :fixed, mount: @identity, order: 2]
  @type t :: %__MODULE__{}

  @doc """
  Value-only attitude input. A live provider implements at(state, source)
  returning a framed Pointing. A replay batch supplies a pointing per row.
  """
  def supplied(provider \\ nil),
    do: %__MODULE__{primary: :supplied, provider: provider, order: 0}

  def inertial(q), do: %__MODULE__{fixed: Quaternion.new!(q)}

  def nadir(yaw \\ :none, opts \\ []),
    do: track(:nadir, if(yaw == :none, do: :velocity, else: yaw), opts)

  def sun_track(secondary, opts \\ []), do: track(:sun, secondary, opts)
  def target_track(target, secondary, opts \\ []), do: track(target, secondary, opts)

  def track(primary, secondary, opts \\ []) do
    opts = Keyword.validate!(opts, [:mount, :provider, :source])

    default_env =
      if opts[:provider] in [FixedEnvironment, CachedEnvironment], do: :accelerations, else: :none

    caps =
      Keyword.validate!(Keyword.get(opts, :source, []),
        orbit: :velocity,
        environment: default_env,
        targets: :velocity
      )

    unless caps[:orbit] in [:velocity, :acceleration, :jerk] and
             caps[:environment] in [:none, :rates, :accelerations] and
             caps[:targets] in [:velocity, :acceleration],
           do: raise(ArgumentError, "invalid source derivative capability")

    %__MODULE__{
      primary: primary,
      secondary: secondary,
      mount: Quaternion.new!(Keyword.get(opts, :mount, @identity)),
      order: min(order(primary, caps), order(secondary, caps))
    }
  end

  def mounted(primary, config, scene \\ nil) do
    Arguments.fields!(
      config,
      ~w(body_to_payload_quaternion roll_reference_inertial),
      "pointing configuration"
    )

    track(
      primary,
      {:inertial, Arguments.unit!(config["roll_reference_inertial"], "roll reference")},
      mount: config["body_to_payload_quaternion"],
      provider: scene && scene.environment_provider
    )
  end

  defp order(d, c) when d in [:velocity, :orbit_normal], do: capability_order(c[:orbit])
  defp order(:nadir, c), do: min(2, 1 + capability_order(c[:orbit]))
  defp order(:sun, c), do: capability_order(c[:environment])
  defp order(:site, c), do: min(order(:nadir, c), order(:sun, c))
  defp order({:bisector, a, b}, c), do: min(order(a, c), order(b, c))
  defp order({:inertial, _}, _), do: 2

  defp order({kind, _}, c) when kind in [:body, :spacecraft],
    do: min(order(:nadir, c), 1 + capability_order(c[:targets]))

  defp capability_order(k) when k in [:velocity, :none], do: 0
  defp capability_order(k) when k in [:acceleration, :rates], do: 1
  defp capability_order(k) when k in [:jerk, :accelerations], do: 2

  def resolve(law, state, source, rates \\ true)

  def resolve(%{fixed: q}, _, _, _) when is_tuple(q),
    do: {:ok, %{quaternion: q, angular_velocity_deg_s: @zero, angular_acceleration_deg_s2: @zero}}

  def resolve(%{primary: :supplied, provider: provider}, state, source, _) do
    result = if provider, do: provider.at(state, source), else: {:ok, source.pointing}

    with {:ok, %Orbital.Foundation.Pointing{} = p} <- result do
      unless Frame.compatible?(p.frame, state.frame),
        do: raise(ArgumentError, "pointing frame must match sampled inertial frame")

      {:ok, %{quaternion: p.quaternion, angular_velocity_deg_s: nil}}
    end
  end

  def resolve(law, state, source, rates) do
    order = if rates, do: law.order, else: 0

    with {:ok, pair} <- geometry(law, state, source, order),
         {:ok, pose} <- result(Native.pointing(pair, law.mount, order)),
         do: {:ok, row(pose)}
  end

  @doc false
  def resolve_many(%{order: 2} = law, inputs), do: gather(law, inputs, [], 0, [])

  # Bound work on a regular scheduler and resolve each batch in epoch order.
  defp gather(_, [], [], _, acc), do: {:ok, Enum.reverse(acc)}

  defp gather(law, inputs, pairs, count, acc) when count == 128 or inputs == [] do
    with {:ok, poses} <- result(Native.pointing_many(Enum.reverse(pairs), law.mount)) do
      gather(law, inputs, [], 0, Enum.reduce(poses, acc, &[row(&1) | &2]))
    end
  end

  defp gather(law, [input | inputs], pairs, count, acc) do
    with {:ok, pair} <- geometry(law, input.state, input, 2),
         do: gather(law, inputs, [pair | pairs], count + 1, acc)
  end

  defp row({q, w, nil}), do: %{quaternion: q, angular_velocity_deg_s: w}

  defp row({q, w, a}),
    do: %{quaternion: q, angular_velocity_deg_s: w, angular_acceleration_deg_s2: a}

  defp result({:error, reason}), do: {:unknown, reason}
  defp result(ok), do: ok

  defp geometry(law, state, source, order) do
    env =
      case law do
        %{primary: :nadir, secondary: {:inertial, _}} -> {:ok, %{}}
        _ -> environment(source, state)
      end

    with {:ok, e} <- env,
         {:ok, z} <- direction(law.primary, state, source, e, order),
         {:ok, r} <- direction(law.secondary, state, source, e, order),
         do: {:ok, {z, r}}
  end

  defp environment(%{scene: scene} = s, state) do
    with {:ok, e} <- SphericalScene.environment_at(scene, state) do
      case s[:prepared_site] do
        nil ->
          {:ok, e}

        {_, p, _} ->
          ground = SphericalScene.inertial(e, p)
          v = if e[:fixed_spin], do: SphericalScene.inertial(e, V.cross(e.fixed_spin, p))

          a =
            if e[:fixed_spin] && s[:acceleration] do
              spin = e.fixed_spin

              SphericalScene.inertial(
                e,
                V.add(
                  V.cross(spin, V.cross(spin, p)),
                  V.cross(Map.get(e, :fixed_spin_rate, @zero), p)
                )
              )
            end

          {:ok,
           Map.merge(e, %{
             target: V.subtract(ground, state.position_km),
             target_rate: subtract(v, state.velocity_km_s),
             target_acceleration: subtract(a, s[:acceleration])
           })}
      end
    end
  end

  defp environment(s, _), do: {:ok, Map.get(s, :environment, %{})}

  # The native evaluator normalizes each Cartesian vector and its derivatives.
  defp direction(:nadir, s, b, _, _),
    do:
      {:ok,
       {V.scale(s.position_km, -1), V.scale(s.velocity_km_s, -1),
        if(b[:acceleration], do: V.scale(b.acceleration, -1))}}

  defp direction(:velocity, s, b, _, _), do: {:ok, {s.velocity_km_s, b[:acceleration], b[:jerk]}}

  defp direction(:orbit_normal, s, b, _, _) do
    r = s.position_km
    v = s.velocity_km_s
    dh = if b[:acceleration], do: V.cross(r, b.acceleration)

    ddh =
      if b[:jerk] && b[:acceleration], do: V.add(V.cross(v, b.acceleration), V.cross(r, b.jerk))

    {:ok, {V.cross(r, v), dh, ddh}}
  end

  defp direction(:sun, _, _, %{sun_direction: u} = e, _),
    do: {:ok, {u, e[:sun_direction_rate], e[:sun_direction_acceleration]}}

  defp direction(:site, _, _, %{target: u} = e, _),
    do: {:ok, {u, e[:target_rate], e[:target_acceleration]}}

  defp direction({:inertial, v}, _, _, _, _), do: {:ok, {v, @zero, @zero}}

  defp direction({kind, id}, s, b, _, _) when kind in [:body, :spacecraft] do
    case get_in(b, [:targets, id]) do
      %StateVector{} = t ->
        if Frame.compatible?(s.frame, t.frame) and s.epoch == t.epoch do
          {:ok,
           {V.subtract(t.position_km, s.position_km),
            V.subtract(t.velocity_km_s, s.velocity_km_s),
            subtract(get_in(b, [:target_accelerations, id]), b[:acceleration])}}
        else
          {:unknown, :incompatible_target}
        end

      _ ->
        {:unknown, :missing_target}
    end
  end

  defp direction({:bisector, a, b}, s, ctx, e, order) do
    with {:ok, x} <- direction(a, s, ctx, e, order),
         {:ok, y} <- direction(b, s, ctx, e, order),
         do: result(Native.bisector(x, y, order))
  end

  defp direction(_, _, _, _, _), do: {:unknown, :missing_direction}
  defp subtract(_, nil), do: nil
  defp subtract(nil, _), do: nil
  defp subtract(a, b), do: V.subtract(a, b)
end
