# From orbital_mission_reference with MIX_ENV=prod. Arguments: NIF path, output directory.
alias Orbital.MissionReference.ReferenceMission
alias Orbital.Reflector.Models.Illumination
alias Illumination.{Indexed, Native}
alias Native.KernelV7

[path, directory | mode] = System.argv()
File.mkdir_p!(directory)

{load_us, :ok} =
  :timer.tc(fn ->
    Native.load!(path)
    :ok
  end)

p =
  ReferenceMission.load!("priv/studies/reference_illumination.json")
  |> ReferenceMission.prepare!()

[asset] = p.assets
[request] = p.requests
{:ok, session, _} = Illumination.prepare(request, asset.capabilities[Illumination], p.context)
# For the two optical microbenchmarks, use exactly the same visible states.
# Select rows where the biased disk really is partially covered.
partial = %{session | target_radius: 3.0, bias_slope: -0.0046}
states =
  if mode in [["partial"], ["contained"]] do
    Enum.filter(asset.trajectory.states, fn state ->
      {:ok, [{value, [range, cosine, power]}]} = Illumination.contributions([state], partial)
      radius = range * :math.tan(session.solar_angle * :math.pi() / 360)
      full = power * cosine / (:math.pi() * radius * radius * 1.0e6)
      radius >= session.target_radius and value > 0 and value < 0.999999 * full
    end)
  else
    Enum.take(asset.trajectory.states, 256)
  end
session = if mode == ["partial"], do: partial, else: session
pairs = Enum.zip(states, [nil | states])
reference = %{session | backend: :elixir}
site = Indexed.pack_site(session)

median = fn f ->
  times =
    for _ <- 1..9 do
      started = System.monotonic_time(:nanosecond)
      f.()
      (System.monotonic_time(:nanosecond) - started) / 1000
    end

  Enum.at(Enum.sort(times), 4)
end

pack = fn ->
  for state <- states, into: <<>> do
    {:ok, packed} = Indexed.pack_state(state, session.scene)
    packed
  end
end

packed = pack.()
File.write!(Path.join(directory, "states.bin"), packed)
File.write!(Path.join(directory, "sites.bin"), site)
descriptor = Illumination.batch_descriptor(session)

IO.puts(
  :json.encode(%{
    load_us: load_us,
    state_table_pack_us: median.(pack),
    state_count: length(states)
  })
)

for size <- [1, 8, 32, 64, 256, 1024, 4096] do
  work =
    for i <- 0..(size - 1) do
      s = rem(i, length(states))
      {s, 0, if(s > 0, do: s - 1)}
    end

  indices = for {s, c, p} <- work, into: <<>>, do: <<s::32, c::32, p || 0xFFFFFFFF::32>>
  File.write!(Path.join(directory, "work-#{size}.bin"), indices)
  run = fn -> KernelV7.evaluate_indexed(packed, site, indices) end
  {cold, output} = :timer.tc(run)
  File.write!(Path.join(directory, "result-#{size}.bin"), output)
  active = Enum.take(states, size)

  native = fn evidence ->
    Illumination.evaluate_indexed(descriptor, active, [session], work, evidence)
  end

  elixir = fn -> Illumination.evaluate_indexed(descriptor, active, [reference], work) end
  pack_batch = fn -> Indexed.pack_batch(active, [session], work) end
  {_, _, _, input_states} = pack_batch.()
  decode = fn -> Indexed.decode_batch(output, work, input_states) end
  a = native.([])
  b = elixir.()
  tolerances = for {_, _, t} <- Illumination.margin_columns(), do: t

  errors =
    Enum.zip_with(a, b, fn a, b ->
      unless Map.take(a, [:index, :status, :known, :passed]) ===
               Map.take(b, [:index, :status, :known, :passed]),
             do: raise("classification mismatch at #{a.index}")

      left = for <<v::float-64 <- a.margins>>, do: v
      right = for <<v::float-64 <- b.margins>>, do: v

      for {{x, y}, i} <- Enum.with_index(Enum.zip(left, right)),
          do: if(Bitwise.band(a.known, Bitwise.bsl(1, i)) != 0, do: abs(x - y), else: 0.0)
    end)
    |> Enum.zip_with(&Enum.max/1)

  unless Enum.zip_with(errors, tolerances, &(&1 <= &2)) |> Enum.all?(),
    do: raise("margin tolerance exceeded #{inspect(errors)}")

  select = Enum.to_list(0..(size - 1))
  us = fn fun -> median.(fun) end

  prepared_reference = fn ->
    for <<s::32, 0::32, p::32 <- indices>> do
      state = binary_part(packed, s * 128, 128)
      prior = if p != 0xFFFFFFFF, do: binary_part(packed, p * 128, 128)
      {:ok, _, _, margins, _} = Illumination.reference_prepared(state, prior, reference)
      margins
    end
  end

  # The request races the bounded call. A worker acknowledges only after its call returns.
  cancellation =
    for _ <- 1..21 do
      owner = self()

      pid =
        spawn(fn ->
          send(owner, {:entering, self()})
          run.()

          receive do
            :cancel -> send(owner, {:ack, self()})
          end
        end)

      receive do
        {:entering, ^pid} -> :ok
      end

      started = System.monotonic_time(:nanosecond)
      send(pid, :cancel)

      receive do
        {:ack, ^pid} -> (System.monotonic_time(:nanosecond) - started) / 1000
      end
    end

  IO.puts(
    :json.encode(%{
      rows: size,
      first_dirty_us: cold,
      native_dirty_us: us.(run),
      native_normal_us:
        if(size == 1,
          do: us.(fn -> KernelV7.evaluate_one(packed, site, indices) end),
          else: :null
        ),
      input_pack_us: us.(pack_batch),
      output_decode_us: us.(decode),
      reference_with_evidence_us:
        us.(fn ->
          Illumination.evaluate_indexed(descriptor, active, [reference], work, select)
        end),
      native_api_us: us.(fn -> native.([]) end),
      native_with_evidence_us: us.(fn -> native.(select) end),
      reference_api_us: us.(elixir),
      prepared_reference_us: us.(prepared_reference),
      cancel_ack_median_us: Enum.sort(cancellation) |> Enum.at(10),
      cancel_ack_max_us: Enum.max(cancellation),
      max_absolute_error: errors,
      scalar_native_us:
        us.(fn ->
          {s, p} = hd(pairs)
          Illumination.evaluate(s, p, session)
        end),
      scalar_elixir_us:
        us.(fn ->
          {s, p} = hd(pairs)
          Illumination.evaluate(s, p, reference)
        end)
    })
  )
end

# Move the inclusive elevation limit across one actual row by one representable value.
{:ok, sample} = Illumination.evaluate(hd(states), nil, reference)
elevation = sample.metrics["elevation_deg"]
<<bits::64>> = <<elevation::float-64>>

configs =
  for b <- [bits - 1, bits, bits + 1] do
    <<limit::float-64>> = <<b::64>>
    %{session | min_elevation: limit}
  end

sites = IO.iodata_to_binary(Enum.map(configs, &Indexed.pack_site/1))
indices = for i <- 0..2, into: <<>>, do: <<0::32, i::32, 0xFFFFFFFF::32>>
File.write!(Path.join(directory, "sites-threshold.bin"), sites)
File.write!(Path.join(directory, "work-threshold.bin"), indices)

File.write!(
  Path.join(directory, "result-threshold.bin"),
  KernelV7.evaluate_indexed(packed, sites, indices)
)

domain_states = packed <> <<0::1024>>
bad = length(states)

domain_work =
  <<0::32, 0::32, 0xFFFFFFFF::32, bad::32, 0::32, 0xFFFFFFFF::32, 1::32, 0::32, bad::32, 0::32,
    0::32, 0xFFFFFFFF::32>>

File.write!(Path.join(directory, "states-domain.bin"), domain_states)
File.write!(Path.join(directory, "work-domain.bin"), domain_work)

File.write!(
  Path.join(directory, "result-domain.bin"),
  KernelV7.evaluate_indexed(domain_states, site, domain_work)
)

all = asset.trajectory.states

work =
  Enum.flat_map(0..(length(all) - 1), fn
    0 -> [{0, 0, nil}]
    i -> [{i, 0, nil}, {i, 0, i - 1}]
  end)

indices = Enum.to_list(0..(length(work) - 1))
native = Illumination.evaluate_indexed(descriptor, all, [session], work, indices)
reference_rows = Illumination.evaluate_indexed(descriptor, all, [reference], work, indices)

counts =
  Enum.zip(native, reference_rows)
  |> Enum.reduce(%{}, fn {a, b}, acc ->
    unless {a.status, a.known, a.passed} === {b.status, b.known, b.passed},
      do: raise("trajectory status mismatch")

    margin_pairs =
      Enum.zip(
        for(<<x::binary-size(8) <- a.margins>>, do: x),
        for(<<x::binary-size(8) <- b.margins>>, do: x)
      )

    metrics =
      for {name, val} <- a.evidence.metrics,
          {x, y} <- Enum.zip(List.wrap(val), List.wrap(Map.fetch!(b.evidence.metrics, name))),
          is_number(x),
          do: {name, <<x::float-64>>, <<y::float-64>>}

    entries = Enum.map(margin_pairs, fn {x, y} -> {"margin", x, y} end) ++ metrics

    Enum.reduce(entries, acc, fn {name, x, y}, acc ->
      Map.update(acc, name, [if(x == y, do: 1, else: 0), 1], fn [same, n] ->
        [same + if(x == y, do: 1, else: 0), n + 1]
      end)
    end)
  end)

IO.puts(:json.encode(%{trajectory_items: length(work), identical_and_total: counts}))
