# From orbital_astro, ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/gravity_layout.exs
# Channel-major alternative. Each output gets contiguous coefficient pairs
# and an independent scalar recurrence. Compare with the row-major fused loop.
defmodule GravityLayout do
  def separate(columns) do
    for i <- 0..7 do
      for {d, rows} <- columns do
        {d, Enum.map(rows, fn {a, b, c} -> {a, b, elem(c, 2 * i), elem(c, 2 * i + 1)} end)}
      end
    end
  end

  def evaluate(channels, radius, {x, y, z}) do
    r2 = x * x + y * y + z * z
    k = radius / r2

    Enum.map(
      channels,
      &columns(&1, {k * x, k * y, k * z, k * radius}, radius / :math.sqrt(r2), 0.0, 0.0)
    )
    |> List.to_tuple()
  end

  defp columns([], _, _, _, sum), do: sum

  defp columns([{d, [{_, _, c, s} | rest]} | tail], {x, y, z, q} = args, re, im, sum) do
    sum = rows(rest, z, q, re, im, 0.0, 0.0, sum + c * re + s * im)
    columns(tail, args, d * (x * re - y * im), d * (x * im + y * re), sum)
  end

  defp rows([], _, _, _, _, _, _, sum), do: sum

  defp rows([{a, b, c, s} | tail], z, q, re, im, r2, i2, sum) do
    az = a * z
    bq = b * q
    r = az * re - bq * r2
    i = az * im - bq * i2
    rows(tail, z, q, r, i, re, im, sum + c * r + s * i)
  end

  def median(fun) do
    fun.()

    Enum.map(1..7, fn _ ->
      elem(:timer.tc(fn -> Enum.each(1..100, fn _ -> fun.() end) end), 0) / 100
    end)
    |> Enum.sort()
    |> Enum.at(3)
  end
end

alias Orbital.Astro.ForceModels.GravityField.{Kernel, Coefficients}

Code.require_file(
  "../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/synthetic.exs",
  __DIR__
)

for n <- [20, 70] do
  {:ok, f} = Coefficients.parse(SyntheticGravity.gfc(n), degree: n)
  k = Kernel.prepare(f.terms, n, n, f.description.radius_km, f.description.mu_km3_s2)
  channels = GravityLayout.separate(k.partials)
  r = {6778.137, 100.0, 51.0}
  fused = fn -> Kernel.partials(k, r) end
  separate = fn -> GravityLayout.evaluate(channels, k.radius, r) end
  true = fused.() == separate.()
  IO.inspect({n, GravityLayout.median(fused), GravityLayout.median(separate)})
end

# At the largest degree, measure a longer series on the same process. Capture
# VM collection counts for each series, and include all evaluation allocations.
{:ok, field} = Coefficients.parse(SyntheticGravity.gfc(360), degree: 360)

k =
  Kernel.prepare(field.terms, 360, 360, field.description.radius_km, field.description.mu_km3_s2)

for mode <- [:acceleration, :partials] do
  eval = Function.capture(Kernel, mode, 2)
  eval.(k, {6778.137, 100.0, 51.0})

  samples =
    for _ <- 1..7 do
      :erlang.garbage_collect()
      {before, _, _} = :erlang.statistics(:garbage_collection)

      {us, _} =
        :timer.tc(fn -> Enum.each(1..20, fn _ -> eval.(k, {6778.137, 100.0, 51.0}) end) end)

      {after_count, _, _} = :erlang.statistics(:garbage_collection)
      {us / 20, after_count - before}
    end

  IO.inspect({360, mode, Enum.sort(samples)})
end
