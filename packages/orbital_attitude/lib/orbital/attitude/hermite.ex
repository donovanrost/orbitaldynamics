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

  @bytes 64
  def prepare(rows) do
    if length(rows) < 2, do: raise(ArgumentError, "two attitude samples required")
    unless spacing(rows) == :ok, do: raise(ArgumentError, "ambiguous attitude sampling interval")

    for row <- rows, into: <<>> do
      {t, q, {x, y, z}} = row
      {a, b, c, d} = Quaternion.new!(q)

      <<t::float-native, a::float-native, b::float-native, c::float-native, d::float-native,
        x::float-native, y::float-native, z::float-native>>
    end
  end

  def epochs(rows), do: for(<<t::float-native, _::binary-size(56) <- rows>>, do: t)

  defp time(rows, i) do
    <<_::binary-size(^i * @bytes), t::float-native, _::binary>> = rows
    t
  end

  defp node(rows, i) do
    <<_::binary-size(^i * @bytes), t::float-native, a::float-native, b::float-native,
      c::float-native, d::float-native, x::float-native, y::float-native, z::float-native,
      _::binary>> = rows

    {t, {a, b, c, d}, {x, y, z}}
  end

  def at(rows, t) do
    # Most histories are uniform except for a short last interval.
    last = div(byte_size(rows), @bytes) - 2
    start = time(rows, 0)
    guess = min(last, max(0, floor((t - start) / (time(rows, 1) - start))))

    i =
      cond do
        t < time(rows, guess) -> search(rows, t, 0, max(0, guess - 1))
        guess < last and t >= time(rows, guess + 1) -> search(rows, t, guess + 1, last)
        true -> guess
      end

    {l, q, w} = node(rows, i)
    {r, p, v} = node(rows, i + 1)
    h = r - l
    p = if dot(q, p) < 0, do: scale(p, -1), else: p
    m = tangent(q, w, h)
    n = tangent(p, v, h)
    delta = add(p, scale(q, -1))
    c = add(scale(delta, 3), add(scale(m, -2), scale(n, -1)))
    b = add(scale(delta, -2), add(m, n))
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

  defp search(_, _, i, i), do: i

  defp search(s, t, i, j) do
    k = div(i + j, 2)
    if t < time(s, k + 1), do: search(s, t, i, k), else: search(s, t, k + 1, j)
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
