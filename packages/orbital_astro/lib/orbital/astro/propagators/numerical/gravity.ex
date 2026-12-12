defmodule Orbital.Astro.Propagators.Numerical.Gravity do
  @moduledoc """
  Central gravity, optionally including the closed-form degree-two zonal term.
  The integration-frame z axis is the body pole. Unnormalised C20 is −J2,
  and fully normalised C20 is −J2/√5.
  """
  alias Orbital.Astro.ForceModels.Force
  alias Orbital.Foundation.Vector3
  @compile {:inline, [radius: 1, central_acceleration: 3, zonal_acceleration: 3]}
  @behaviour Force
  def id, do: "numerical.gravity"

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

  @impl true
  def partials(prepared, _, r, _, _, []) do
    radius = radius(r)

    if radius > 0 do
      {mu, zonal} = if is_tuple(prepared), do: prepared, else: {prepared, 0.0}
      inv2 = 1.0 / (radius * radius)
      k = -mu / :math.pow(radius, 3)
      j = zonal / :math.pow(radius, 5)
      z = elem(r, 2)
      q = 5.0 * (z * z / (radius * radius))
      central = Vector3.scale(r, k)

      a =
        if is_tuple(prepared),
          do: Vector3.add(central, zonal_acceleration(r, j, q)),
          else: central

      gradient =
        for i <- 0..2, l <- 0..2 do
          ri = elem(r, i)
          rl = elem(r, l)
          delta = if i == l, do: 1.0, else: 0.0
          factor = q - if(i == 2, do: 3.0, else: 1.0)
          dq = if(l == 2, do: 10 * z, else: 0.0) - 2 * q * rl

          k * (delta - 3 * ri * rl * inv2) +
            j * (delta * factor + ri * inv2 * (dq - 5 * rl * factor))
        end

      {a, List.to_tuple(gradient), nil, []}
    else
      {:error, {:invalid_state, :position_km}}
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

  defp terms({_, _, z} = position, mu, zonal_scale) do
    radius = radius(position)

    if radius > 0 do
      pm = central_acceleration(position, mu, radius)
      z2 = z * z / (radius * radius)
      k = zonal_scale / :math.pow(radius, 5)
      {pm, zonal_acceleration(position, k, 5.0 * z2)}
    else
      {:error, {:invalid_state, :position_km}}
    end
  end

  defp zonal_acceleration({x, y, z}, k, q),
    do: {k * x * (q - 1.0), k * y * (q - 1.0), k * z * (q - 3.0)}

  defp radius({x, y, z}), do: :math.sqrt(x * x + y * y + z * z)

  defp central_acceleration({x, y, z}, mu, radius) do
    scale = -mu / :math.pow(radius, 3)
    {x * scale, y * scale, z * scale}
  end
end
