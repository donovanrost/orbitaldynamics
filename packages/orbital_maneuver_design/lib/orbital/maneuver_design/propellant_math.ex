defmodule Orbital.ManeuverDesign.PropellantMath do
  @moduledoc false
  def propellant(mass, dv, exhaust) do
    x = dv / exhaust
    # Avoid cancellation for small orbit-maintenance allocations.
    if x < 1.0e-4,
      do: mass * x * (1 - x * (0.5 - x * (1 / 6 - x / 24))),
      else: mass * (1 - :math.exp(-x))
  end

  def capacity(usable, floor, exhaust) do
    x = usable / floor

    if x < 1.0e-4,
      do: exhaust * x * (1 - x * (0.5 - x * (1 / 3 - x / 4))),
      else: exhaust * :math.log(1 + x)
  end

  def close?(a, b) when is_number(a) and is_number(b),
    do: abs(a - b) <= 1.0e-9 * max(1, max(abs(a), abs(b)))

  def close?(_, _), do: false
end
