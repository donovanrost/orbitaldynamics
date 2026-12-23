defmodule Orbital.Attitude.Law do
  @moduledoc """
  A body-to-inertial law. Source data is supplied separately at each epoch.
  A mount maps body coordinates into the payload whose +Z and +X axes define
  pointing and roll. All angular velocities are spatial, in degrees per second.
  """
  alias Orbital.Foundation.{Arguments, Frame, Quaternion, StateVector}
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Astro.SphericalScene
  alias Orbital.Astro.Environment.{CachedEnvironment, FixedEnvironment}
  @zero {0.0, 0.0, 0.0}
  @identity {1.0, 0.0, 0.0, 0.0}
  @deg 180 / :math.pi()
  defstruct [:provider, :primary, :secondary, :fixed, mount: @identity, method: :analytic]
  @type t :: %__MODULE__{}

  @doc """
  Value-only attitude input. A live provider implements at(state, source)
  returning a framed Pointing. A replay batch supplies a pointing per row.
  """
  def supplied(provider \\ nil),
    do: %__MODULE__{primary: :supplied, provider: provider, method: :fd}

  def inertial(q), do: %__MODULE__{fixed: Quaternion.new!(q)}

  def nadir(yaw \\ :none, opts \\ []),
    do: track(:nadir, if(yaw == :none, do: :velocity, else: yaw), opts)

  def sun_track(secondary, opts \\ []), do: track(:sun, secondary, opts)
  def target_track(target, secondary, opts \\ []), do: track(target, secondary, opts)

  def track(primary, secondary, opts \\ []) do
    method = if analytic?(primary, opts) and analytic?(secondary, opts), do: :analytic, else: :fd

    %__MODULE__{
      primary: primary,
      secondary: secondary,
      mount: Quaternion.new!(Keyword.get(opts, :mount, @identity)),
      method: method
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

  defp analytic?(d, opts) when d in [:velocity, :orbit_normal],
    do: Keyword.get(opts, :acceleration, false)

  defp analytic?(d, opts) when d in [:site, :sun],
    do:
      opts[:provider] in [FixedEnvironment, CachedEnvironment] or
        Keyword.get(opts, :environment_rates, false)

  defp analytic?({:bisector, a, b}, opts), do: analytic?(a, opts) and analytic?(b, opts)
  defp analytic?(:nadir, _), do: true
  defp analytic?({kind, _}, _) when kind in [:inertial, :body, :spacecraft], do: true

  def resolve(law, state, source, rates \\ true)

  def resolve(%{fixed: q}, _, _, _) when is_tuple(q),
    do: {:ok, %{quaternion: q, angular_velocity_deg_s: @zero}}

  def resolve(%{primary: :supplied, provider: provider}, state, source, _) do
    result = if provider, do: provider.at(state, source), else: {:ok, source.pointing}

    with {:ok, %Orbital.Foundation.Pointing{} = p} <- result do
      unless Frame.compatible?(p.frame, state.frame),
        do: raise(ArgumentError, "pointing frame must match sampled inertial frame")

      {:ok, %{quaternion: p.quaternion, angular_velocity_deg_s: nil}}
    end
  end

  def resolve(law, state, source, rates) do
    geometry =
      case law do
        %{primary: :nadir, secondary: {:inertial, _}} -> {:ok, %{}}
        _ -> environment(source, state)
      end

    with {:ok, env} <- geometry,
         {:ok, z, dz} <- direction(law.primary, state, source, env),
         {:ok, r, dr} <- direction(law.secondary, state, source, env),
         {:ok, x, y, a, n} <- Orbital.Attitude.Alignment.axes(z, r) do
      if rates and law.method == :analytic and (is_nil(dz) or is_nil(dr)) do
        {:unknown, :missing_direction_rate}
      else
        q = Quaternion.multiply(Quaternion.from_axes(x, y, z), law.mount)
        # z cross dz fixes transverse spin. Projecting dx onto y fixes roll.
        w =
          if rates and law.method == :analytic do
            roll = (V.dot(y, dr) - a * V.dot(y, dz)) / n
            V.scale(V.add(V.cross(z, dz), V.scale(z, roll)), @deg)
          end

        {:ok,
         %{
           quaternion: q,
           angular_velocity_deg_s: w,
           primary: z,
           secondary: r,
           sun: env[:sun_direction],
           target: env[:target]
         }}
      end
    end
  end

  defp environment(%{scene: scene} = s, state) do
    with {:ok, e} <- SphericalScene.environment_at(scene, state) do
      case s[:prepared_site] do
        nil ->
          {:ok, e}

        {_, p, _} ->
          ground = SphericalScene.inertial(e, p)
          v = if e[:fixed_spin], do: SphericalScene.inertial(e, V.cross(e.fixed_spin, p))

          with {:ok, d, dd} <-
                 unit(V.subtract(ground, state.position_km), subtract(v, state.velocity_km_s)) do
            {:ok, Map.merge(e, %{target: d, target_rate: dd})}
          end
      end
    end
  end

  defp environment(s, _), do: {:ok, Map.get(s, :environment, %{})}

  defp direction(:nadir, s, _, _),
    do: unit(V.scale(s.position_km, -1), V.scale(s.velocity_km_s, -1))

  defp direction(:velocity, s, b, _), do: unit(s.velocity_km_s, b[:acceleration])

  defp direction(:orbit_normal, s, b, _) do
    r = s.position_km
    unit(V.cross(r, s.velocity_km_s), if(b[:acceleration], do: V.cross(r, b.acceleration)))
  end

  defp direction(:sun, _, _, %{sun_direction: u} = e), do: unit(u, e[:sun_direction_rate])
  defp direction(:site, _, _, %{target: u} = e), do: {:ok, u, e[:target_rate]}
  defp direction({:inertial, v}, _, _, _), do: unit(v, @zero)

  defp direction({kind, id}, s, b, _) when kind in [:body, :spacecraft] do
    case get_in(b, [:targets, id]) do
      %StateVector{} = t ->
        if Frame.compatible?(s.frame, t.frame) and s.epoch == t.epoch do
          unit(
            V.subtract(t.position_km, s.position_km),
            V.subtract(t.velocity_km_s, s.velocity_km_s)
          )
        else
          {:unknown, :incompatible_target}
        end

      _ ->
        {:unknown, :missing_target}
    end
  end

  defp direction({:bisector, a, b}, s, ctx, e) do
    with {:ok, x, dx} <- direction(a, s, ctx, e), {:ok, y, dy} <- direction(b, s, ctx, e) do
      unit(V.add(x, y), if(dx && dy, do: V.add(dx, dy)))
    end
  end

  defp direction(_, _, _, _), do: {:unknown, :missing_direction}
  defp subtract(nil, _), do: nil
  defp subtract(a, b), do: V.subtract(a, b)

  defp unit(v, dv) do
    n = V.norm(v)

    if n < 1.0e-12 do
      {:unknown, :pointing_direction_undefined}
    else
      u = V.scale(v, 1 / n)
      {:ok, u, if(dv, do: V.scale(V.subtract(dv, V.scale(u, V.dot(dv, u))), 1 / n))}
    end
  end
end
