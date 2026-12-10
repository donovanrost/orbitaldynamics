# From orbital_mission_reference with MIX_ENV=prod. Arguments: NIF path, output directory.
alias Orbital.MissionReference.ReferenceMission
alias Orbital.Reflector.Models.Illumination
alias Illumination.{Indexed, Native}
alias Native.KernelV4

[path, directory] = System.argv()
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
states = Enum.take(asset.trajectory.states, 256)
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
  run = fn -> KernelV4.evaluate_indexed(packed, site, indices) end
  {cold, output} = :timer.tc(run)
  File.write!(Path.join(directory, "result-#{size}.bin"), output)
  active = Enum.take(states, size)

  native = fn evidence ->
    Illumination.evaluate_indexed(descriptor, active, [session], work, evidence)
  end

  elixir = fn -> Illumination.evaluate_indexed(descriptor, active, [reference], work) end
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
          do: us.(fn -> KernelV4.evaluate_one(packed, site, indices) end),
          else: :null
        ),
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
  KernelV4.evaluate_indexed(packed, sites, indices)
)
