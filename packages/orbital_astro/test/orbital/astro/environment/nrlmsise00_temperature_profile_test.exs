defmodule Orbital.Astro.Environment.NRLMSISE00.TemperatureProfileTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Environment.NRLMSISE00.TemperatureProfile

  test "clamped cubic reproduces an analytic inverse-temperature profile and its column integral" do
    radius = 6350.0
    top = 72.5
    bottom = 32.5
    span = TemperatureProfile.geopotential(bottom, top, radius)
    coordinate = fn z -> TemperatureProfile.geopotential(z, top, radius) / span end
    inverse = fn x -> (4 + x - 2 * x * x + x ** 3) / 1000 end
    temperature = fn z -> 1 / inverse.(coordinate.(z)) end

    gradient = fn z ->
      x = coordinate.(z)
      dx = ((radius + top) / (radius + z)) ** 2 / span
      -(1 - 4 * x + 3 * x * x) * dx * temperature.(z) ** 2 / 1000
    end

    nodes = Enum.map([top, 55.0, 45.0, bottom], &{&1, temperature.(&1)})
    profile = TemperatureProfile.prepare(nodes, gradient.(top), gradient.(bottom), radius)

    for z <- [top, 68, 55, 53, 45, 43, bottom] do
      x = coordinate.(z)
      integral = (4 * x + x ** 2 / 2 - 2 * x ** 3 / 3 + x ** 4 / 4) / 1000
      gravity = 980 / (1 + top / radius) ** 2

      ratio =
        temperature.(top) / temperature.(z) * :math.exp(-28 * gravity * span * integral / 831.4)

      {t, factor} = TemperatureProfile.evaluate(profile, z, 28, 980)
      assert_in_delta t, temperature.(z), 1.0e-12
      assert_in_delta factor, ratio, 1.0e-13 * ratio
    end
  end
end
