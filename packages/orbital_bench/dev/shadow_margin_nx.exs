defmodule ShadowMarginNx do
  import Nx.Defn

  defn margin(x, y, z, sx, sy, sz) do
    axial = x * sx + y * sy + z * sz
    dx = x - axial * sx
    dy = y - axial * sy
    dz = z - axial * sz
    Nx.max(axial, Nx.sqrt(dx * dx + dy * dy + dz * dz) - 6378.137)
  end

  defp scalar([x, y, z, sx, sy, sz]) do
    axial = x * sx + y * sy + z * sz
    dx = x - axial * sx
    dy = y - axial * sy
    dz = z - axial * sz
    max(axial, :math.sqrt(dx * dx + dy * dy + dz * dz) - 6378.137)
  end

  defp median_us(f) do
    for(_ <- 1..51, do: elem(:timer.tc(f), 0)) |> Enum.sort() |> Enum.at(25)
  end

  def compare(path) do
    rows =
      for <<x::float-native-64, y::float-native-64, z::float-native-64, sx::float-native-64,
            sy::float-native-64, sz::float-native-64 <- File.read!(path)>>,
          do: [x, y, z, sx, sy, sz]

    for n <- [32, 256, 4096] do
      inputs = Enum.take(Stream.cycle(rows), n)

      columns =
        for i <- 0..5 do
          for row <- inputs, into: <<>>, do: <<Enum.at(row, i)::float-native-64>>
        end

      File.write!(path <> ".#{n}", columns)
      compiled = Nx.Defn.jit(&margin/6, compiler: EXLA, client: :host)

      resident =
        Enum.map(columns, &Nx.from_binary(&1, :f64, backend: {EXLA.Backend, client: :host}))

      run = fn ->
        apply(compiled, Enum.map(columns, &Nx.from_binary(&1, :f64))) |> Nx.to_binary()
      end

      warm = fn -> apply(compiled, resident) |> Nx.to_binary() end
      reference = fn -> Enum.map(inputs, &scalar/1) end
      {cold, output} = :timer.tc(run)
      actual = for <<v::float-native-64 <- output>>, do: v
      expected = reference.()
      error = Enum.zip_with(actual, expected, &abs(&1 - &2)) |> Enum.max()

      unless error < 1.0e-8 and
               Enum.all?(Enum.zip(actual, expected), fn {a, b} -> a >= 0 == b >= 0 end),
             do: raise("shadow margin mismatch")

      File.write!(
        path <> ".#{n}.reference",
        for(v <- expected, into: <<>>, do: <<v::float-native-64>>)
      )

      IO.puts(
        :json.encode(%{
          rows: n,
          cold_us: cold,
          host_input_us: median_us(run),
          resident_input_us: median_us(warm),
          elixir_us: median_us(reference),
          max_error_km: error
        })
      )
    end
  end
end
