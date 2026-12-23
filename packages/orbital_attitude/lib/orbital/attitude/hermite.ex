defmodule Orbital.Attitude.Hermite do
  @moduledoc "Unit quaternion cubic Hermite interpolation with spatial endpoint rates."
  alias Orbital.Foundation.{Quaternion, Vector3}
  @rad :math.pi() / 180
  @doc false
  def spacing([_, _ | _] = rows), do: check_pairs(rows)
  def spacing(_), do: {:error, :insufficient_attitude_samples}

  defp check_pairs([_]), do: :ok

  defp check_pairs([{t, q, w}, {u, p, v} = next | tail]) do
    if ambiguous?(u - t, dot(Quaternion.new!(q), Quaternion.new!(p)), w, v),
      do: {:error, :ambiguous_attitude_interval},
      else: check_pairs([next | tail])
  end

  defp ambiguous?(h, d, w, v),
    do: h <= 0 or abs(d) < 1.0e-12 or h * max(Vector3.norm(w), Vector3.norm(v)) >= 180

  def prepare(rows) do
    unless length(rows) >= 2, do: raise(ArgumentError, "two attitude samples required")

    rows
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.map(fn [{t, q, w}, {u, p, v}] ->
      h = u - t
      q = Quaternion.new!(q)
      p = Quaternion.new!(p)
      d = dot(q, p)

      if ambiguous?(h, d, w, v),
        do: raise(ArgumentError, "ambiguous attitude sampling interval")

      p = if d < 0, do: scale(p, -1), else: p
      m = tangent(q, w, h)
      n = tangent(p, v, h)
      delta = add(p, scale(q, -1))
      c = add(scale(delta, 3), add(scale(m, -2), scale(n, -1)))
      b = add(scale(delta, -2), add(m, n))
      {t, u, q, m, c, b}
    end)
    |> List.to_tuple()
  end

  def at(spans, t) do
    {l, r, q, m, c, b} = search(spans, t, 0, tuple_size(spans) - 1)
    h = r - l
    f = (t - l) / h
    p = add(q, scale(add(m, scale(add(c, scale(b, f)), f)), f))
    dp = add(m, scale(add(scale(c, 2), scale(b, 3 * f)), f))
    ddp = add(scale(c, 2), scale(b, 6 * f))
    # The scalar normalization derivative cancels in the vector part of p' p*.
    n2 = dot(p, p)
    w = Vector3.scale(spatial(dp, p), 2 / (@rad * h * n2))

    a =
      Vector3.subtract(
        Vector3.scale(spatial(ddp, p), 2 / (@rad * h * h * n2)),
        Vector3.scale(w, 2 * dot(dp, p) / (h * n2))
      )

    %{quaternion: Quaternion.new!(p), angular_velocity_deg_s: w, angular_acceleration_deg_s2: a}
  end

  defp search(s, _, i, i), do: elem(s, i)

  defp search(s, t, i, j) do
    k = div(i + j, 2)
    if t < elem(elem(s, k), 1), do: search(s, t, i, k), else: search(s, t, k + 1, j)
  end

  defp tangent({w, x, y, z}, v, h) do
    u = {x, y, z}
    {a, b, c} = Vector3.add(Vector3.scale(v, w), Vector3.cross(v, u))
    scale({-Vector3.dot(v, u), a, b, c}, h * @rad / 2)
  end

  defp spatial({a, b, c, d}, {w, x, y, z}),
    do:
      {w * b - a * x - c * z + d * y, w * c - a * y - d * x + b * z,
       w * d - a * z - b * y + c * x}

  defp dot({a, b, c, d}, {w, x, y, z}), do: a * w + b * x + c * y + d * z
  defp add({a, b, c, d}, {w, x, y, z}), do: {a + w, b + x, c + y, d + z}
  defp scale({a, b, c, d}, k), do: {a * k, b * k, c * k, d * k}
end
