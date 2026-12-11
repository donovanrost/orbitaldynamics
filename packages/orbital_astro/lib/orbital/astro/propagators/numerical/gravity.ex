defmodule Orbital.Astro.Propagators.Numerical.Gravity do
  @moduledoc """
  Central gravity, optionally including the closed-form degree-two zonal term.
  The integration-frame z axis is the body pole. Unnormalised C20 is −J2,
  and fully normalised C20 is −J2/√5.
  """
  alias Orbital.Astro.ForceModels.Force
  alias Orbital.Foundation.Vector3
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
  def zonal_j2(mu, radius, j2), do: {mu, radius, j2}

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
    radius = Vector3.norm(position)

    if radius > 0,
      do: Vector3.scale(position, -mu / :math.pow(radius, 3)),
      else: {:error, {:invalid_state, :position_km}}
  end

  def acceleration({mu, radius, j2}, _, position, _, _) do
    with {{_, _, _} = pm, zonal} <- terms(position, mu, radius, j2) do
      Vector3.add(pm, zonal)
    end
  end

  def components(position, mu, radius, j2) do
    case terms(position, mu, radius, j2) do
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

  defp terms({x, y, z} = position, mu, equatorial_radius, j2) do
    radius = Vector3.norm(position)

    if radius > 0 do
      pm = Vector3.scale(position, -mu / :math.pow(radius, 3))
      z2 = z * z / (radius * radius)
      k = 1.5 * j2 * mu * equatorial_radius * equatorial_radius / :math.pow(radius, 5)
      {pm, {k * x * (5.0 * z2 - 1.0), k * y * (5.0 * z2 - 1.0), k * z * (5.0 * z2 - 3.0)}}
    else
      {:error, {:invalid_state, :position_km}}
    end
  end
end
