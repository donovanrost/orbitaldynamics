defmodule Orbital.Radiation.TrappedFlux do
  @moduledoc """
  Prepared NASA AE8/AP8 maps. Supply the exact ModelWeb bytes for the chosen
  phase and its historical field. No file access or network access occurs here.
  The model and its immutable native resource may be shared across processes.
  """
  alias Orbital.Radiation.{Native, Spectrum}
  alias Orbital.Foundation.{Frame, Epoch, Trajectory}
  alias Orbital.Astro.FrameTransform
  alias Orbital.Events.EventSearch.Source
  @enforce_keys [:resource, :provenance]
  defstruct @enforce_keys

  @maps %{
    ae8min: {8, 1964, "4cea68a560a98e3efab4ec3b02a78a026c077453f179606a9a598698cfa34734"},
    ae8max: {7, 1970, "73cf3ad873c8adea48c27eb7628621a03937d9f6c17b55805d32692e636815e8"},
    ap8min: {2, 1964, "e381b3aaa88a120e6ee9e8cc0645d0205ca947924d2bf32e86a105044749ebf8"},
    ap8max: {2, 1970, "e21fced8e9c2e97d6bf4824173bed1af803b9f52ca261c49106b0c58e609a7de"}
  }
  @jc "5d50984f71a9372d1d8dd366014ec3014ce02d9dc87169ded9d5954af80a01f3"
  @gsfc "413cad61300fbe4e44e586ad52d1c29f44a9ce4732b9192e378df026e102985c"
  defp digest(data), do: Base.encode16(:crypto.hash(:sha256, data), case: :lower)

  def prepare!(model, map, field) do
    {id, year, pin} = Map.fetch!(@maps, model)

    {name, epoch, field_pin} =
      if model == :ap8max, do: {"gsfc_12_66", 1970, @gsfc}, else: {"jensen_cain", 1960, @jc}

    unless digest(map) == pin and digest(field) == field_pin,
      do: raise(ArgumentError, "map or field SHA-256 mismatch for #{model}")

    provenance = %{
      "model" => Atom.to_string(model),
      "species" => if(id == 2, do: "proton", else: "electron"),
      "field" => name,
      "field_epoch" => epoch,
      "field_convention" => "irbem_historical_geodetic_angles",
      "map_sha256" => pin,
      "field_sha256" => field_pin,
      "interpolation" => "nasa_trara",
      "lm" => "hilton_field_moment_rk4_50",
      "b0_nt_l3" => 31165.3,
      "differential" => "clipped_secant_0.001_mev"
    }

    ref = "#{model}@sha256:" <> Orbital.Artifact.CanonicalTerm.digest!(provenance)

    %__MODULE__{
      resource: Native.prepare(map, field, id, year),
      provenance: Map.put(provenance, "ref", ref)
    }
  end

  @doc "Evaluate a list of ITRF {x,y,z} positions in km."
  def flux(model, positions, energies),
    do: evaluate(model, Enum.map(positions, &position/1), false, grid(energies))

  def magnetic_coordinates(model, positions),
    do: evaluate(model, Enum.map(positions, &position/1), false, [])

  @doc "Evaluate {L, B/B0} pairs directly. The field vector and B columns are unused (zero)."
  def lookup(model, pairs, energies) do
    points =
      Enum.map(pairs, fn {l, b} when is_number(l) and l > 0 and is_number(b) and b >= 0 ->
        {l * 1.0, b * 1.0, 0.0}
      end)

    evaluate(model, points, true, grid(energies))
  end

  defp position({x, y, z}), do: {x * 1.0, y * 1.0, z * 1.0}

  defp grid([_ | _] = es) do
    Enum.reduce(es, 0, fn e, prev ->
      unless is_number(e) and e > prev,
        do: raise(ArgumentError, "expected increasing positive energies in MeV")

      e
    end)

    Enum.map(es, &(&1 * 1.0))
  end

  defp grid(_), do: raise(ArgumentError, "energy grid required")

  defp evaluate(model, points, lookup, energies) do
    {i, d, f, s, c} = Native.evaluate(model.resource, points, lookup, energies)

    %Spectrum{
      integral: i,
      differential: d,
      flags: f,
      spatial: s,
      coordinates: c,
      energies_mev: energies,
      provenance:
        Map.put(
          model.provenance,
          "coordinates",
          if(lookup, do: "caller_l_b_over_b0", else: "itrf_km")
        )
    }
  end

  @doc "Use trajectory states as given, or sample a bounded Source at step_s including its end."
  def sample(model, source, energies, opts \\ [])

  def sample(model, %Trajectory{states: states} = traj, energies, opts) do
    opts = Keyword.validate!(opts, [:step_s, :earth_orientation])

    if Keyword.has_key?(opts, :step_s) do
      sample(
        model,
        Source.from_trajectory!(traj, interpolation: Source.interpolation(traj)),
        energies,
        opts
      )
    else
      states(model, states, length(states), energies, opts[:earth_orientation])
    end
  end

  def sample(model, %Source{} = source, energies, opts) do
    opts = Keyword.validate!(opts, [:step_s, :earth_orientation])
    step = Keyword.fetch!(opts, :step_s)
    a = Epoch.to_seconds(source.start)
    b = Epoch.to_seconds(source.stop)

    unless is_number(step) and step > 0 and (b - a) / step <= 999_999,
      do: raise(ArgumentError, "invalid step or too many samples")

    times =
      Stream.concat(
        Stream.map(0..(ceil((b - a) / step) - 1), &(a + &1 * step))
        |> Stream.take_while(&(&1 < b)),
        [b]
      )

    states(
      model,
      Stream.map(times, fn t ->
        case Source.at(source, t) do
          {:ok, state} -> state
          other -> raise ArgumentError, "unavailable trajectory sample: #{inspect(other)}"
        end
      end),
      ceil((b - a) / step) + 1,
      energies,
      opts[:earth_orientation]
    )
  end

  @chunk_size 4096
  defp states(model, states, count, energies, policy) do
    energies = grid(energies)

    if count > 1_000_000 or count * length(energies) > 10_000_000,
      do: raise(ArgumentError, "spectrum exceeds batch limits")

    # Validate the grid before launching workers or invoking a source callback.
    template = evaluate(model, [], false, energies)

    if count <= @chunk_size do
      chunk(model, states, energies, policy)
    else
      # Source callbacks remain ordered in the caller. Each worker owns only
      # one chunk of states and shares the immutable field and map resource.
      chunks =
        states
        |> Stream.chunk_every(@chunk_size)
        |> Task.async_stream(
          fn batch ->
            try do
              chunk(model, batch, energies, policy)
            rescue
              e in [ArgumentError, ArithmeticError] -> {:invalid, e}
            end
          end,
          max_concurrency: min(6, System.schedulers_online()),
          timeout: :infinity
        )
        |> Enum.map(fn
          {:ok, {:invalid, e}} -> raise e
          {:ok, s} -> s
        end)

      epochs = Enum.flat_map(chunks, & &1.epochs)
      Enum.reduce(epochs, nil, &ordered!/2)

      Enum.reduce(
        [:integral, :differential, :spatial, :coordinates, :flags],
        %{template | epochs: epochs},
        fn key, s ->
          Map.replace!(s, key, IO.iodata_to_binary(Enum.map(chunks, &Map.fetch!(&1, key))))
        end
      )
    end
  end

  defp ordered!(epoch, prev) do
    if prev != nil and
         (epoch.scale != prev.scale or Epoch.to_seconds(epoch) <= Epoch.to_seconds(prev)),
       do: raise(ArgumentError, "ordered epochs on one time scale required")

    epoch
  end

  defp chunk(model, states, energies, policy) do
    {pts, epochs} =
      Enum.reduce(states, {[], []}, fn state, {pts, epochs} ->
        epoch = ordered!(state.epoch, List.first(epochs))
        {[position(itrf!(state, policy)) | pts], [epoch | epochs]}
      end)

    %{evaluate(model, Enum.reverse(pts), false, energies) | epochs: Enum.reverse(epochs)}
  end

  @doc false
  def itrf!(state, policy) do
    if state.frame == Frame.itrf() do
      state.position_km
    else
      case FrameTransform.prepare(state.frame, Frame.itrf(), state.epoch, policy) do
        {:ok, transform} -> FrameTransform.Prepared.position(transform, state.position_km)
        {:error, reason} -> raise ArgumentError, "ITRF transform failed: #{inspect(reason)}"
      end
    end
  end
end
