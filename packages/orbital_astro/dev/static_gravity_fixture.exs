# From orbital_astro, regenerate with the reference Elixir evaluator:
# mix run dev/static_gravity_fixture.exs --write
defmodule StaticGravityFixture do
  alias Orbital.Astro.ForceModels.GravityField.Kernel, as: FieldKernel
  alias Orbital.Astro.ForceModels.GravityField.Native

  # Complete retained triangles, including explicit zero coefficients.
  defp pair(0, 0), do: {1.0, 0.0}
  defp pair(1, _), do: {0.0, 0.0}
  defp pair(2, 0), do: {-0.00048416537, 0.0}

  defp pair(n, m) do
    scale = 1.0e-7 / (1 + n * n)

    {scale * (rem(37 * n + 47 * m, 101) - 50),
     if(m == 0, do: 0.0, else: scale * (rem(67 * n + 29 * m, 103) - 51))}
  end

  def rows(backend) do
    for degree <- [0, 2, 20, 30, 70, 120, 121, 360], into: "" do
      order = if degree == 30, do: 12, else: degree
      pairs = for n <- 0..degree, m <- 0..min(n, order), into: %{}, do: {{n, m}, pair(n, m)}
      kernel = FieldKernel.prepare(pairs, degree, order, 6378.1363, 398_600.4415)
      table = if backend == Native, do: Native.pack(kernel), else: kernel

      for {x, y, z} = r <- [
            {6800.0, 1050.0, -720.0},
            {0.0, 0.0, 6800.0},
            {5100.0, -3000.0, -2450.0}
          ],
          into: "" do
        a = backend.acceleration(table, r)
        p = backend.partials(table, r)
        bytes = for v <- Tuple.to_list(a) ++ Tuple.to_list(p), into: "", do: <<v::float>>
        "#{degree} #{order} #{x} #{y} #{z} #{Base.encode16(bytes)}\n"
      end
    end
  end
end

if System.argv() == ["--write"] do
  File.write!(
    Path.expand("../test/fixtures/gravity/static.txt", __DIR__),
    StaticGravityFixture.rows(Orbital.Astro.ForceModels.GravityField.Kernel)
  )
end
