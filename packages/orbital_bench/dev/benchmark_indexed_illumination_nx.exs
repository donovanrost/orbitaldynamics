# From orbital_bench, run with the corpus produced by benchmark_indexed_illumination.exs.
defmodule IndexedIlluminationNx do
  import Nx.Defn
  @pi :math.pi()

  defnp(length3(v), do: Nx.sqrt(Nx.sum(v * v)))
  defnp(degrees(x), do: x * 180.0 / Nx.tensor(@pi, type: :f64))

  defnp(inertial(state, v),
    do:
      Nx.stack([
        state[7] * v[0] + state[10] * v[1] + state[13] * v[2],
        state[8] * v[0] + state[11] * v[1] + state[14] * v[2],
        state[9] * v[0] + state[12] * v[1] + state[15] * v[2]
      ])
  )

  defnp geo(state, c) do
    p = state[0..2]
    sun = state[3..5]
    v = p - c[3..5]
    range = length3(v)
    dir = -v / range
    elevation = degrees(Nx.asin(Nx.clip(Nx.sum(v * c[0..2]) / range, -1, 1)))
    solar = degrees(Nx.asin(Nx.clip(Nx.sum(c[0..2] * sun), -1, 1)))
    axial = Nx.sum(p * sun)
    shadow = Nx.max(axial, length3(p - sun * axial) - c[6])
    norm = length3(dir + sun)
    normal = Nx.select(norm < Nx.tensor(1.0e-12, type: :f64), 0.0, (dir + sun) / norm)
    cosine = Nx.max(0.0, Nx.sum(normal * sun))
    incidence = degrees(Nx.acos(Nx.clip(cosine, -1, 1)))
    ground = Nx.max(0.0, Nx.sin(elevation * Nx.tensor(@pi, type: :f64) / 180.0))
    diameter = 2.0 * range * 1000.0 * c[7]
    power = Nx.select(shadow >= 0, c[8] * c[9] * cosine * c[10] * c[11], 0.0)

    irradiance =
      power * ground / (Nx.tensor(@pi, type: :f64) * (diameter / 2.0) * (diameter / 2.0))

    {inertial(state, normal), norm - Nx.tensor(1.0e-12, type: :f64), shadow, solar, elevation,
     incidence, diameter, irradiance, ground}
  end

  defn kernel(states, sites, work) do
    state = Nx.take(states, work[[.., 0]]) |> Nx.vectorize(:item)
    site = Nx.take(sites, work[[.., 1]]) |> Nx.vectorize(:item)
    prior_index = work[[.., 2]]
    old = Nx.take(states, Nx.max(prior_index, 0)) |> Nx.vectorize(:item)
    {normal, spec, shadow, solar, elev, inc, diam, irr, ground} = geo(state, site)
    {previous, old_spec, _, _, _, _, _, _, _} = geo(old, site)

    cross =
      Nx.stack([
        previous[1] * normal[2] - previous[2] * normal[1],
        previous[2] * normal[0] - previous[0] * normal[2],
        previous[0] * normal[1] - previous[1] * normal[0]
      ])

    rate_known = Nx.vectorize(prior_index, :item) >= 0 and spec >= 0 and old_spec >= 0
    rate = degrees(Nx.atan2(length3(cross), Nx.sum(normal * previous))) / (state[6] - old[6])

    margins =
      Nx.stack([
        elev - site[13],
        elev - site[12],
        site[15] - solar,
        shadow,
        spec,
        site[16] - inc,
        Nx.select(rate_known, 1.0, 0.0),
        Nx.select(rate_known, site[17] - rate, 0.0),
        Nx.tensor(0.05, type: :f64) - site[18] / diam,
        diam / 1000.0 - 2.0 * site[19],
        irr - site[14]
      ])

    known =
      0x7FF - Nx.select(rate_known, 0, 192) - Nx.select(ground > 0, 0, 512) -
        Nx.select(shadow >= 0, 0, 1024)

    {Nx.devectorize(margins), Nx.devectorize(known)}
  end
end

[dir] = System.argv()

matrix = fn file, width ->
  values = for <<v::float-64 <- File.read!(Path.join(dir, file))>>, do: v
  Nx.tensor(values, type: :f64) |> Nx.reshape({:auto, width})
end

states = matrix.("states.bin", 16)
alias Orbital.Reflector.Models.Illumination
alias Orbital.MissionReference.ReferenceMission

p =
  ReferenceMission.load!(
    Application.app_dir(:orbital_mission_reference, "priv/studies/reference_illumination.json")
  )
  |> ReferenceMission.prepare!()

[asset] = p.assets
[request] = p.requests
{:ok, session, _} = Illumination.prepare(request, asset.capabilities[Illumination], p.context)
source = File.read!(Path.join(dir, "states.bin"))
tolerances = for {_, _, t} <- Illumination.margin_columns(), do: t
compiled = Nx.Defn.jit(&IndexedIlluminationNx.kernel/3, compiler: EXLA, client: :host)

for fixture <- [1, 8, 32, 64, 256, 1024, 4096, "threshold"] do
  size = if fixture == "threshold", do: 3, else: fixture
  sites = matrix.(if(fixture == "threshold", do: "sites-threshold.bin", else: "sites.bin"), 20)
  sessions = for fields <- Nx.to_list(sites), do: %{session | min_elevation: Enum.at(fields, 12)}

  indices =
    for <<s::32, c::32, p::32 <- File.read!(Path.join(dir, "work-#{fixture}.bin"))>>,
      do: [s, c, if(p == 0xFFFFFFFF, do: -1, else: p)]

  work = Nx.tensor(indices, type: :s64)

  run = fn [s, c, w] ->
    {m, k} = compiled.(s, c, w)
    {Nx.to_binary(m), Nx.to_binary(k)}
  end

  inputs = [states, sites, work]
  {cold, {values, known}} = :timer.tc(fn -> run.(inputs) end)
  expected = File.read!(Path.join(dir, "result-#{fixture}.bin"))
  predicted = for <<v::float-native-64 <- values>>, do: v
  masks = for <<v::signed-native-32 <- known>>, do: v

  comparison =
    for <<0, mask::16, pass::16, _::binary-size(168), margins::binary-size(88) <- expected>>,
      do: {mask, pass, for(<<m::float-64 <- margins>>, do: m)}

  classify = fn margins, mask ->
    margins
    |> Enum.with_index()
    |> Enum.reduce(0, fn {x, i}, acc ->
      bit = Bitwise.bsl(1, i)

      if Bitwise.band(mask, bit) != 0 and if(i == 0, do: x > 0, else: x >= 0),
        do: acc + bit,
        else: acc
    end)
  end

  adjudicate = fn ->
    Enum.zip([Enum.chunk_every(predicted, 11), masks, indices])
    |> Enum.map(fn {actual, mask, [s, c, p]} ->
      near =
        Enum.zip(actual, tolerances)
        |> Enum.with_index()
        |> Enum.any?(fn {{x, t}, i} ->
          Bitwise.band(mask, Bitwise.bsl(1, i)) != 0 and t > 0 and abs(x) <= t
        end)

      if near do
        state = binary_part(source, s * 128, 128)
        prior = if p >= 0, do: binary_part(source, p * 128, 128)

        {:ok, k, passed, bytes, _} =
          Illumination.reference_prepared(state, prior, Enum.fetch!(sessions, c))

        {for(<<x::float-64 <- bytes>>, do: x), k, passed, :reference}
      else
        {actual, mask, classify.(actual, mask), :tensor}
      end
    end)
  end

  {fallback_us, results} = :timer.tc(adjudicate)

  errors =
    Enum.zip_with(results, comparison, fn {actual, mask, passed, _},
                                          {expected_mask, pass, expected} ->
      unless mask == expected_mask and passed == pass, do: raise("classification mismatch")

      for {{x, y}, i} <- Enum.with_index(Enum.zip(actual, expected)),
          do: if(Bitwise.band(mask, Bitwise.bsl(1, i)) != 0, do: abs(x - y), else: 0.0)
    end)
    |> Enum.zip_with(&Enum.max/1)

  unless Enum.zip_with(errors, tolerances, &(&1 <= &2)) |> Enum.all?(),
    do: raise("margin tolerance exceeded")

  unless length(masks) == size and length(comparison) == size, do: raise("unexpected result size")
  resident = Enum.map(inputs, &Nx.backend_transfer(&1, {EXLA.Backend, client: :host}))

  median = fn args ->
    for(_ <- 1..9, do: elem(:timer.tc(fn -> run.(args) end), 0)) |> Enum.sort() |> Enum.at(4)
  end

  IO.puts(
    :json.encode(%{
      fixture: fixture,
      rows: size,
      cold_us: cold,
      host_classification_us: fallback_us,
      adjudicated_rows: Enum.count(results, &(elem(&1, 3) == :reference)),
      transfer_and_output_us: median.(inputs),
      resident_and_output_us: median.(resident),
      max_absolute_error: errors
    })
  )
end
