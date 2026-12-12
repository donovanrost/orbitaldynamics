defmodule Orbital.Astro.ForceModels.ThirdBodyKernelTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.ForceModels.ThirdBody.Kernel
  alias Orbital.Foundation.Vector3

  test "differential acceleration agrees with an independent 80-digit direct evaluation" do
    path = Path.expand("../../../fixtures/third_body/acceleration.csv", __DIR__)

    for row <- File.stream!(path) |> Stream.drop(1) do
      [label | numbers] = row |> String.trim() |> String.split(",")

      [gm, sx, sy, sz, rx, ry, rz, ax, ay, az] =
        Enum.map(numbers, fn n ->
          {v, ""} = Float.parse(n)
          v
        end)

      actual = Kernel.evaluate(gm, {sx, sy, sz}, {rx, ry, rz}, false)
      expected = {ax, ay, az}

      assert Vector3.norm(Vector3.subtract(actual, expected)) <= 1.0e-14 * Vector3.norm(expected),
             label
    end
  end

  test "the distant-body limit has radial stretching and transverse compression" do
    r = {2.0, 3.0, 4.0}
    distance = 1.0e9
    gm = 1.0e11
    expected = Vector3.scale({4.0, -3.0, -4.0}, gm / distance ** 3)
    actual = Kernel.evaluate(gm, {distance, 0, 0}, r, false)

    assert Vector3.norm(Vector3.subtract(actual, expected)) <
             2 * Vector3.norm(r) / distance * Vector3.norm(expected)
  end

  test "singular body positions return domain errors" do
    assert {:error, :third_body_encounter} = Kernel.evaluate(1, {1, 2, 3}, {1, 2, 3}, true)
    assert {:error, :zero_third_body_range} = Kernel.evaluate(1, {0, 0, 0}, {1, 2, 3}, false)
  end
end
