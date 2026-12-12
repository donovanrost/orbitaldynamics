defmodule Orbital.Astro.StateCovariance.ManeuverPrior do
  @moduledoc """
  Impulsive maneuver execution covariance for the three delta-v selectors.
  Fixed standard deviations are in km/s, proportional terms are dimensionless,
  and the transverse standard deviation applies independently to each normal axis.
  """
  alias Orbital.Foundation.{Arguments, Vector3}
  alias Orbital.Foundation.Maneuver.ImpulsiveBurn

  def gates(
        %ImpulsiveBurn{delta_v_km_s: dv},
        fixed_magnitude,
        relative_magnitude,
        fixed_pointing,
        relative_pointing
      ) do
    speed = Vector3.norm(dv)

    if speed > 0 and
         Enum.all?(
           [fixed_magnitude, relative_magnitude, fixed_pointing, relative_pointing],
           &(Arguments.finite_number?(&1) and &1 >= 0)
         ) do
      longitudinal = fixed_magnitude ** 2 + (speed * relative_magnitude) ** 2
      transverse = fixed_pointing ** 2 + (speed * relative_pointing) ** 2
      u = Vector3.scale(dv, 1 / speed)

      {:ok,
       for i <- 0..2 do
         for j <- 0..2 do
           (longitudinal - transverse) * elem(u, i) * elem(u, j) +
             if(i == j, do: transverse, else: 0)
         end
       end}
    else
      {:error, :invalid_maneuver_prior}
    end
  end
end
