defmodule Orbital.Link.Atmosphere.Climatology.Grid do
  @moduledoc false
  # The geographic origin excludes padding. Longitude wraps at west, not at the first
  # padding column. The latitude step is signed in file order.
  defstruct [:rows, :cols, :north, :west, :dy, :dx, :pad, :encoding, :data]

  def new(rows, cols, lat, west, dy, pad, encoding) do
    %__MODULE__{
      rows: rows,
      cols: cols,
      north: lat,
      west: west,
      dy: dy,
      dx: abs(dy),
      pad: pad,
      encoding: encoding
    }
  end

  def position(g, lat, lon) do
    x = lon - g.west
    x = (x - 360 * floor(x / 360)) / g.dx + g.pad
    y = (lat - g.north) / g.dy + g.pad
    i = min(floor(y), g.rows - 2)
    j = min(floor(x), g.cols - 2)
    {i, j, y - i, x - j}
  end

  def coordinates(g, i, j), do: {g.north + (i - g.pad) * g.dy, g.west + (j - g.pad) * g.dx}

  def corners({i, j, _, _}), do: [{i, j}, {i, j + 1}, {i + 1, j}, {i + 1, j + 1}]

  def at(%{cols: cols, data: data, encoding: enc}, i, j) do
    read(data, i * cols + j, enc)
  end

  defp read(data, k, :float) do
    <<_::binary-size(^k * 8), v::float, _::binary>> = data
    v
  end

  for size <- [16, 32] do
    defp read(data, k, {unquote(size), scale}) do
      <<_::binary-size(^k * unquote(div(size, 8))), v::signed-size(unquote(size)), _::binary>> =
        data

      v / scale
    end
  end

  def bilinear(g, lat, lon), do: bilinear(g, position(g, lat, lon))

  # Read a complete cell in one match. The two rows are separated by a
  # known stride, so no sub-binaries or per-corner offset lookups are needed.
  for bits <- [16, 32] do
    def cell(%{encoding: {unquote(bits), scale}, cols: cols, data: data}, {i, j, _, _}) do
      offset = (i * cols + j) * unquote(div(bits, 8))
      gap = (cols - 2) * unquote(div(bits, 8))

      <<_::binary-size(^offset), a::signed-size(unquote(bits)), b::signed-size(unquote(bits)),
        _::binary-size(^gap), c::signed-size(unquote(bits)), d::signed-size(unquote(bits)),
        _::binary>> = data

      {a / scale, b / scale, c / scale, d / scale}
    end
  end

  def cell(g, {i, j, _, _}),
    do: {at(g, i, j), at(g, i, j + 1), at(g, i + 1, j), at(g, i + 1, j + 1)}

  def bilinear(g, pos) do
    {a, b, c, d} = cell(g, pos)
    blend(pos, a, b, c, d)
  end

  def blend({_, _, y, x}, a, b, c, d), do: lerp(lerp(a, b, x), lerp(c, d, x), y)
  def lerp(a, b, t), do: a + (b - a) * t

  # P.1144 Annex 1, Keys cubic convolution (a = -0.5). The supplied
  # guard cells already account for pole reflection and longitude shift.
  def bicubic(g, lat, lon) do
    {row, col, y, x} = position(g, lat, lon)
    i = min(row, g.rows - 3)
    j = min(col, g.cols - 3)
    x = x + (col - j)
    y = y + (row - i)
    cubic(row(g, i - 1, j, x), row(g, i, j, x), row(g, i + 1, j, x), row(g, i + 2, j, x), y)
  end

  defp row(g, i, j, x),
    do: cubic(at(g, i, j - 1), at(g, i, j), at(g, i, j + 1), at(g, i, j + 2), x)

  defp cubic(a, b, c, d, t),
    do: b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)))
end
