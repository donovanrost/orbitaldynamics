# From orbital_bench, run dev/variational_rhs/build.sh with Rust 1.93 or newer
# then ERL_FLAGS="+S 1:1" mix run dev/variational_rhs/compare.exs.
defmodule VariationalBench.Native do
  def load(path), do: :erlang.load_nif(String.to_charlist(path), 0)
  def rhs(_), do: :erlang.nif_error(:not_loaded)
end

defmodule VariationalBench do
  import Nx.Defn
  alias Orbital.Astro.Propagators.Numerical.{Gravity, Variational}

  defn kernel(input) do
    rv = Nx.slice_along_axis(input, 0, 3, axis: 1)
    v = Nx.slice_along_axis(input, 3, 3, axis: 1)
    r = Nx.slice_along_axis(rv, 0, 1, axis: 2)
    dr = Nx.slice_along_axis(rv, 1, 6, axis: 2)
    z = Nx.slice_along_axis(r, 2, 1, axis: 1)
    dz = Nx.slice_along_axis(dr, 2, 1, axis: 1)
    mag2 = Nx.sum(r * r, axes: [1], keep_axes: true)
    radial = Nx.sum(r * dr, axes: [1], keep_axes: true) / mag2
    central = -398_600.4418 / Nx.pow(mag2, 1.5)
    zonal = 1.5 * 0.00108262668 * 398_600.4418 * 6378.1363 * 6378.1363 / Nx.pow(mag2, 2.5)
    q = 5 * z * z / mag2
    f = q - Nx.reshape(Nx.tensor([1, 1, 3]), {1, 3, 1})
    a = (central + zonal * f) * r

    da =
      central * (dr - 3 * r * radial) +
        zonal * (f * dr + r * (10 * z * dz / mag2 - (2 * q + 5 * f) * radial))

    Nx.concatenate([v, Nx.concatenate([a, da], axis: 2)], axis: 1)
  end

  def median(fun) do
    Enum.map(1..11, fn _ -> elem(:timer.tc(fun), 0) end) |> Enum.sort() |> Enum.at(5)
  end

  def run(n) do
    gravity = Gravity.zonal_j2(398_600.4418, 6378.1363, 0.00108262668)
    {:ok, rhs, _} = Variational.compile([{Gravity, gravity}], [], :analytic)

    items =
      for i <- 1..n do
        t = 0.03 * i
        r = {6778 * :math.cos(t), 6778 * :math.sin(t), 1000 * :math.sin(2 * t)}
        v = {-7.6 * :math.sin(t), 7.6 * :math.cos(t), 0.5}
        columns = for j <- 1..12, do: {:math.sin(t + j), :math.cos(t - j), 0.5 * j}
        {dr, dv} = Enum.split(columns, 6)
        {[r | dr], [v | dv]}
      end

    encode = fn terms ->
      for {rs, vs} <- terms,
          group <- [rs, vs],
          k <- 0..2,
          col <- group,
          into: <<>>,
          do: <<elem(col, k)::float-native-64>>
    end

    elixir = fn -> Enum.map(items, fn {rs, vs} -> {vs, rhs.(0, rs, vs)} end) end
    data = encode.(items)
    native = fn -> VariationalBench.Native.rhs(data) end
    nx = Nx.Defn.jit(&kernel/1, compiler: EXLA, client: :host)

    transfer = fn ->
      Nx.from_binary(data, :f64, backend: {EXLA.Backend, client: :host}) |> Nx.reshape({n, 6, 7})
    end

    execute = fn tensor -> nx.(tensor) |> Nx.to_binary() end
    {cold, output} = :timer.tc(fn -> execute.(transfer.()) end)
    resident = transfer.()
    ref = encode.(elixir.())
    values = fn bytes -> for <<x::float-native-64 <- bytes>>, do: x end

    errors =
      for bytes <- [native.(), output] do
        true = byte_size(bytes) == byte_size(ref)
        Enum.zip_reduce(values.(ref), values.(bytes), 0.0, fn a, b, m -> max(m, abs(a - b)) end)
      end

    true = Enum.max(errors) < 1.0e-12

    IO.inspect(%{
      items: n,
      pack_us: median(fn -> encode.(items) end),
      decode_us: median(fn -> values.(ref) end),
      elixir_us: median(elixir),
      native_us: median(native),
      exla_cold_us: cold,
      exla_transfer_and_extract_us: median(fn -> execute.(transfer.()) end),
      exla_resident_and_extract_us: median(fn -> execute.(resident) end),
      max_abs_error: errors
    })
  end
end

:ok = VariationalBench.Native.load(Path.join(__DIR__, "target/release/libvariational_rhs"))
Enum.each([1, 64, 1024, 4096], &VariationalBench.run/1)
