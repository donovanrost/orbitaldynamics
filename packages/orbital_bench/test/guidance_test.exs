defmodule Orbital.Bench.GuidanceTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  @path Path.expand("../native/observation/tests/guidance/ground.txt", __DIR__)
  @n :math.sqrt(398_600.4418 / 7200.0 ** 3)
  test "ground regenerates the host study within its registered tolerances" do
    rows = Orbital.Bench.Guidance.rows()

    if System.get_env("UPDATE_GUIDANCE") == "1" do
      File.write!(@path, Enum.map(rows, &[Enum.join(&1, " "), "\n"]))
    end

    lines = File.read!(@path) |> String.split("\n", trim: true)
    assert length(lines) == length(rows)

    for {line, [kind | values]} <- Enum.zip(lines, rows) do
      [^kind | fields] = String.split(line)

      stored =
        Enum.map(fields, fn field ->
          {v, ""} = Float.parse(field)
          v
        end)

      assert length(values) == length(stored)

      width =
        cond do
          length(values) >= 10 -> 10
          kind in ["mount", "hold"] -> 4
          true -> 0
        end

      {inputs, row} = Enum.split(values, length(values) - width)
      {saved, expected} = Enum.split(stored, length(stored) - width)

      for {x, y} <- Enum.zip(inputs, saved) do
        if is_integer(x),
          do: assert(x == y),
          else: assert_in_delta(x, y, 1.0e-12 * max(1.0, abs(y)))
      end

      compare(row, expected)
    end
  end

  defp compare([], []), do: :ok

  defp compare(q, r) when length(q) == 4,
    do: assert(Q.distance_deg(q, r) * :math.pi() / 180 <= 1.0e-11)

  defp compare(row, expected) do
    {q, [x, y, z, a, b, c]} = Enum.split(row, 4)
    {r, [u, v, w, d, e, f]} = Enum.split(expected, 4)
    compare(q, r)
    assert V.norm(V.subtract({x, y, z}, {u, v, w})) <= 1.0e-12 * max(@n, V.norm({u, v, w}))

    assert V.norm(V.subtract({a, b, c}, {d, e, f})) <=
             max(1.0e-15, 1.0e-12 * @n * @n + 1.0e-9 * V.norm({d, e, f}))
  end
end
