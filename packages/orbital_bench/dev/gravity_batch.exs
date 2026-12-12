# From orbital_bench after building the optional gravity_field library.
alias Orbital.Astro.ForceModels.GravityField.{Kernel, Native, Coefficients}

Code.require_file(
  "../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/synthetic.exs",
  __DIR__
)

defmodule GravityBatch do
  import Nx.Defn

  def tables(columns) do
    table = for {_, rows} <- columns, do: List.to_tuple(rows)
    count = length(table)

    padded =
      for n <- 0..(count - 1) do
        for {rows, m} <- Enum.with_index(table) do
          if n < m,
            do: {0.0, 0.0, List.duplicate(0.0, 16) |> List.to_tuple()},
            else: elem(rows, n - m)
        end
      end

    get = fn fun -> Nx.tensor(Enum.map(padded, fn row -> Enum.map(row, fun) end), type: :f64) end
    diag = columns |> Enum.map(&elem(&1, 0)) |> Enum.scan(1.0, &*/2)

    {get.(fn {a, _, _} -> a end), get.(fn {_, b, _} -> b end),
     get.(fn {_, _, c} -> for i <- 0..7, do: elem(c, 2 * i) end),
     get.(fn {_, _, c} -> for i <- 0..7, do: elem(c, 2 * i + 1) end),
     Nx.tensor([1.0 | Enum.drop(diag, -1)], type: :f64)}
  end

  defn rhs(input, {a, b, c, s, d}) do
    x = input[[.., 0, 0]] |> Nx.new_axis(1)
    y = input[[.., 1, 0]] |> Nx.new_axis(1)
    z = input[[.., 2, 0]] |> Nx.new_axis(1)
    mag2 = x * x + y * y + z * z
    k = 6378.1363 / mag2
    q = 6378.1363 * k
    z = z * k
    m = Nx.iota(Nx.shape(d))
    phi = Nx.atan2(y, x) * m
    sectoral = Nx.sqrt(q) * d * Nx.pow(Nx.sqrt(x * x + y * y) * k, m)
    sr = sectoral * Nx.cos(phi)
    si = sectoral * Nx.sin(phi)
    zeros = Nx.broadcast(0.0, Nx.shape(sr)) |> Nx.as_type(:f64)
    initial = Nx.broadcast(Nx.tensor(0, type: :f64), {Nx.axis_size(input, 0), 8})

    {_, sums, _, _, _, _, _, _, _, _, _, _, _, _, _} =
      while {n = 0, sums = initial, r1 = zeros, i1 = zeros, r2 = zeros, i2 = zeros, z, q, m, sr,
             si, a, b, c, s},
            n < Nx.axis_size(d, 0) do
        az = Nx.take(a, n) * z
        bq = Nx.take(b, n) * q
        diagonal = Nx.broadcast(m == n, Nx.shape(sr))
        real = Nx.select(diagonal, sr, az * r1 - bq * r2)
        imag = Nx.select(diagonal, si, az * i1 - bq * i2)
        sums = sums + Nx.dot(real, Nx.take(c, n)) + Nx.dot(imag, Nx.take(s, n))
        {n + 1, sums, real, imag, r1, i1, z, q, m, sr, si, a, b, c, s}
      end

    xx = sums[[.., 3]]
    xy = sums[[.., 4]]
    xz = sums[[.., 5]]
    yy = sums[[.., 6]]
    yz = sums[[.., 7]]
    h = Nx.stack([xx, xy, xz, xy, yy, yz, xz, yz, -xx - yy], axis: 1) |> Nx.reshape({:auto, 3, 3})
    dr = Nx.slice_along_axis(input, 0, 3, axis: 1) |> Nx.slice_along_axis(1, 6, axis: 2)
    da = Nx.dot(h, [2], [0], dr, [1], [0])
    acc = Nx.slice_along_axis(sums, 0, 3, axis: 1) |> Nx.new_axis(2)

    Nx.concatenate(
      [Nx.slice_along_axis(input, 3, 3, axis: 1), Nx.concatenate([acc, da], axis: 2)],
      axis: 1
    )
  end

  def reference(module, k, items) do
    Enum.map(items, fn {rs, vs} ->
      {x, y, z, xx, xy, xz, yy, yz} = module.partials(k, hd(rs))
      matrix = {{xx, xy, xz}, {xy, yy, yz}, {xz, yz, -xx - yy}}

      {vs,
       [{x, y, z} | Enum.map(tl(rs), &Orbital.Astro.EarthOrientation.Matrix.rotate(matrix, &1))]}
    end)
  end

  def pack(items) do
    for {rs, vs} <- items,
        group <- [rs, vs],
        axis <- 0..2,
        col <- group,
        into: <<>>,
        do: <<elem(col, axis)::float-native-64>>
  end

  def median(fun),
    do: Enum.map(1..5, fn _ -> elem(:timer.tc(fun), 0) end) |> Enum.sort() |> Enum.at(2)
end

{:ok, f} = Coefficients.parse(SyntheticGravity.gfc(70), degree: 70)
k = Kernel.prepare(f.terms, 70, 70, f.description.radius_km, f.description.mu_km3_s2)
:ok = Native.load("../orbital_astro/native/gravity_field/target/release/liborbital_gravity_field")
native = Native.pack(k)
backend = {EXLA.Backend, client: :host}

tables =
  GravityBatch.tables(k.partials)
  |> Tuple.to_list()
  |> Enum.map(&Nx.backend_transfer(&1, backend))
  |> List.to_tuple()

jit = Nx.Defn.jit(&GravityBatch.rhs/2, compiler: EXLA, client: :host)

for n <- [1, 64, 1024, 4096] do
  items =
    for i <- 1..n do
      t = i * 0.03
      r = {6778 * :math.cos(t), 6778 * :math.sin(t), 500 * :math.sin(t * 2)}
      cols = for j <- 1..12, do: {:math.sin(t + j), :math.cos(t - j), 0.5 * j}
      {dr, dv} = Enum.split(cols, 6)
      {[r | dr], [{-7.6 * :math.sin(t), 7.6 * :math.cos(t), 0.5} | dv]}
    end

  bytes = GravityBatch.pack(items)
  transfer = fn -> Nx.from_binary(bytes, :f64, backend: backend) |> Nx.reshape({n, 6, 7}) end
  input = transfer.()
  exec = fn input -> jit.(input, tables) |> Nx.to_binary() end
  {cold, output} = :timer.tc(fn -> exec.(input) end)
  ref = GravityBatch.reference(Kernel, k, items) |> GravityBatch.pack()
  native_output = GravityBatch.reference(Native, native, items) |> GravityBatch.pack()
  values = fn bytes -> for <<x::float-native-64 <- bytes>>, do: x end

  err =
    for result <- [output, native_output] do
      true = byte_size(result) == byte_size(ref)
      Enum.zip_reduce(values.(result), values.(ref), 0.0, fn x, y, e -> max(e, abs(x - y)) end)
    end

  true = Enum.max(err) < 1.0e-13
  med = &GravityBatch.median/1

  IO.inspect(
    {n,
     %{
       cold_us: cold,
       max_abs_error: err,
       pack_us: med.(fn -> GravityBatch.pack(items) end),
       elixir_us: med.(fn -> GravityBatch.reference(Kernel, k, items) end),
       native_us: med.(fn -> GravityBatch.reference(Native, native, items) end),
       resident_extract_us: med.(fn -> exec.(input) end),
       transfer_extract_us: med.(fn -> exec.(transfer.()) end)
     }}
  )
end

# A real scalar adaptive integration using the batched EXLA kernel with one
# lane. Identity tangent columns return the Cartesian Jacobian. Composition,
# orientation, time stepping, packing and retained STM outputs are timed.
defmodule GravityBatchForce do
  alias Orbital.Astro.ForceModels.GravityField

  def prepare(opts, s) do
    with {:ok, p} <- GravityField.prepare(opts, s) do
      backend = {EXLA.Backend, client: :host}

      tables =
        GravityBatch.tables(p.kernel.partials)
        |> Tuple.to_list()
        |> Enum.map(&Nx.backend_transfer(&1, backend))
        |> List.to_tuple()

      jit = Nx.Defn.jit(&GravityBatch.rhs/2, compiler: EXLA, client: :host)
      {:ok, %{p | module: __MODULE__, kernel: {tables, jit, backend}}}
    end
  end

  defdelegate describe(p), to: GravityField
  defdelegate partials(p, t, r, v, aux, params), to: GravityField
  defdelegate acceleration(p, t, r, v, aux), to: GravityField

  def partials({tables, jit, backend}, {x, y, z}) do
    bytes =
      for value <- [
            x,
            1,
            0,
            0,
            0,
            0,
            0,
            y,
            0,
            1,
            0,
            0,
            0,
            0,
            z,
            0,
            0,
            1,
            0,
            0,
            0 | List.duplicate(0, 21)
          ],
          into: <<>>,
          do: <<value::float-native-64>>

    input = Nx.from_binary(bytes, :f64, backend: backend) |> Nx.reshape({1, 6, 7})

    <<_::binary-size(168), ax::float-native-64, xx::float-native-64, xy::float-native-64,
      xz::float-native-64, _::binary-size(24), ay::float-native-64, _::float-native-64,
      yy::float-native-64, yz::float-native-64, _::binary-size(24), az::float-native-64,
      _::binary>> = Nx.to_binary(jit.(input, tables))

    {ax, ay, az, xx, xy, xz, yy, yz}
  end
end

alias Orbital.Astro.{Scenario, Propagators.Numerical}
alias Orbital.Astro.ForceModels.GravityField
alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, Vector3}
epoch = Epoch.new!(10000, :tai)

state =
  StateVector.new!(
    {6778.137, 100.0, 51.0},
    {-0.3, 7.6, 0.81},
    epoch,
    Frame.earth_inertial_j2000()
  )

s =
  Scenario.new!(:orbit, Spacecraft.new!(:sat, 100.0), state,
    duration_s: 86400,
    output_step_s: 900
  )

solver = {Numerical.DOP853, [abs_position_km: 1.0e-7, abs_velocity_km_s: 1.0e-10, rel: 1.0e-12]}
opts = [field: f, body_frame: {:uniform_rotation, epoch, 0.0, 7.292115e-5}]

for workload <- [:day, :fleet] do
  run = fn choice ->
    {mod, options} =
      if choice == :native,
        do: {GravityField, Keyword.put(opts, :backend, :native)},
        else: {choice, opts}

    forces = [{mod, options}]

    case workload do
      :day ->
        {:ok, result} = Numerical.propagate_variational(s, forces, solver, [])
        Process.put({:mesh, choice}, result.trajectory.assumptions.controller.stats)
        [{result.trajectory.states, result.stm}]

      :fleet ->
        config = %{scenario: %{s | duration_s: 7200}, forces: forces, integrator: solver}

        states =
          for i <- 0..3,
              do: %{state | position_km: put_elem(state.position_km, 0, 6778.137 + 150 * i)}

        {:ok, items} =
          Numerical.propagate_many(
            Numerical.descriptor(s),
            [config],
            states,
            for(i <- 0..3, do: {i, 0, 0, 9}),
            outputs: [:state, :stm]
          )

        Enum.map(items, fn {:ok, item} -> {item.states, item.stm} end)
    end
  end

  reference = run.(GravityField)
  native_result = run.(:native)
  IO.inspect({workload, :rust_states_and_stm_exactly_equal, native_result == reference})
  true = native_result == reference
  actual = run.(GravityBatchForce)

  if workload == :day,
    do:
      IO.inspect(
        {:day_meshes,
         for(
           choice <- [GravityField, :native, GravityBatchForce],
           do: {choice, Process.get({:mesh, choice})}
         )}
      )

  errors =
    for {{states, ms}, {refs, rms}} <- Enum.zip(actual, reference) do
      positions =
        Enum.zip_with(states, refs, fn a, b ->
          Vector3.subtract(a.position_km, b.position_km) |> Vector3.norm()
        end)

      matrices =
        Enum.zip_with(ms, rms, fn a, b ->
          (Enum.zip_with(a, b, fn x, y -> (x - y) * (x - y) end) |> Enum.sum() |> :math.sqrt()) /
            (Enum.map(b, &(&1 * &1)) |> Enum.sum() |> :math.sqrt())
        end)

      {Enum.max(positions), Enum.max(matrices)}
    end

  IO.inspect({:integration_deltas, workload, errors})
  true = Enum.all?(errors, fn {r, h} -> r < 1.0e-5 and h < 1.0e-7 end)
  IO.inspect({workload, :exla_us, GravityBatch.median(fn -> run.(GravityBatchForce) end), errors})
end
