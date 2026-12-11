defmodule Orbital.Astro.Propagators.Numerical.Gravity do
  @moduledoc """
  Central gravity, optionally including the closed-form degree-two zonal term.
  The integration-frame z axis is the body pole. Unnormalised C20 is −J2,
  and fully normalised C20 is −J2/√5.
  """
  alias Orbital.Astro.ForceModels.Force
  alias Orbital.Foundation.Vector3
  @compile {:inline, [radius: 1, central_acceleration: 3]}
  @behaviour Force
  @impl true
  def prepare(config, %{central_body: body}) when is_list(config) do
    with true <- Keyword.keyword?(config) and Keyword.keys(config) -- [:degree, :order] == [],
         mu when is_number(mu) and mu > 0 <- body.mu_km3_s2 do
      case {Keyword.get(config, :degree, 0), Keyword.get(config, :order, 0)} do
        {0, 0} ->
          {:ok, point_mass(mu)}

        {2, 0}
        when is_number(body.j2) and is_number(body.equatorial_radius_km) and
               body.equatorial_radius_km > 0 ->
          {:ok, zonal_j2(mu, body.equatorial_radius_km, body.j2)}

        _ ->
          {:error, :unsupported_gravity}
      end
    else
      _ -> {:error, :invalid_gravity}
    end
  end

  def prepare(_, _), do: {:error, :invalid_gravity}

  @doc false
  def point_mass(mu), do: mu
  @doc false
  def zonal_j2(mu, radius, j2), do: {mu, 1.5 * j2 * mu * radius * radius}

  @impl true
  def describe(p),
    do: %{
      model: :gravity,
      degree: if(is_tuple(p), do: 2, else: 0),
      order: 0,
      position_only: true,
      estimable_parameters: []
    }

  @impl true
  def acceleration(mu, _, position, _, _) when is_number(mu) do
    radius = radius(position)

    if radius > 0,
      do: central_acceleration(position, mu, radius),
      else: {:error, {:invalid_state, :position_km}}
  end

  def acceleration({mu, zonal_scale}, _, position, _, _) do
    with {{_, _, _} = pm, zonal} <- terms(position, mu, zonal_scale) do
      Vector3.add(pm, zonal)
    end
  end

  def components(position, mu, radius, j2) do
    {^mu, zonal_scale} = zonal_j2(mu, radius, j2)

    case terms(position, mu, zonal_scale) do
      {:error, _} ->
        raise ArithmeticError, "J2 propagation requires non-zero radius"

      {pm, zonal} ->
        %{
          point_mass_acceleration_km_s2: pm,
          j2_acceleration_km_s2: zonal,
          total_acceleration_km_s2: Vector3.add(pm, zonal)
        }
    end
  end

  defp terms({x, y, z} = position, mu, zonal_scale) do
    radius = radius(position)

    if radius > 0 do
      pm = central_acceleration(position, mu, radius)
      z2 = z * z / (radius * radius)
      k = zonal_scale / :math.pow(radius, 5)
      {pm, {k * x * (5.0 * z2 - 1.0), k * y * (5.0 * z2 - 1.0), k * z * (5.0 * z2 - 3.0)}}
    else
      {:error, {:invalid_state, :position_km}}
    end
  end

  defp radius({x, y, z}), do: :math.sqrt(x * x + y * y + z * z)

  defp central_acceleration({x, y, z}, mu, radius) do
    scale = -mu / :math.pow(radius, 3)
    {x * scale, y * scale, z * scale}
  end
end
