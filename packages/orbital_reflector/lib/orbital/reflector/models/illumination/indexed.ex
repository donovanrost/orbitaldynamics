defmodule Orbital.Reflector.Models.Illumination.Indexed do
  @moduledoc false

  alias Orbital.Astro.SphericalScene
  alias Orbital.Reflector.Models.Illumination.Native.KernelV9

  @none 0xFFFFFFFF

  @doc "Coordinate and layout identity for an indexed illumination evaluation."
  def batch_descriptor(%{scene: scene}) do
    %{
      version: 4,
      center: scene.body.name,
      frame: scene.frame,
      time_system: scene.time_scale,
      environment: {scene.environment_provider, scene.environment_config},
      body: scene.body
    }
  end

  def run(descriptor, states, sessions, work, evidence_indices, reference, evidence) do
    unless sessions != [] and length(sessions) <= 4096 and length(states) <= 8192 and
             length(work) <= 4096 and Enum.all?(sessions, &(batch_descriptor(&1) === descriptor)),
           do: raise(ArgumentError, "invalid indexed illumination descriptor or table size")

    backend = hd(sessions).backend

    unless Enum.all?(sessions, &(&1.backend == backend)),
      do: raise(ArgumentError, "mixed numerical backends")

    ns = length(states)
    nc = length(sessions)
    count = length(work)
    index? = fn n, bound -> is_integer(n) and n >= 0 and n < bound end

    unless Enum.all?(work, fn
             {s, c, p} -> index?.(s, ns) and index?.(c, nc) and (is_nil(p) or index?.(p, ns))
             _ -> false
           end),
           do: raise(ArgumentError, "work index outside table")

    unless Enum.all?(evidence_indices, &index?.(&1, count)),
      do: raise(ArgumentError, "invalid evidence index")

    requested = MapSet.new(evidence_indices)
    configs = List.to_tuple(sessions)

    results =
      case backend do
        {:native, 9} ->
          Enum.zip_with(evaluate(states, sessions, work), work, fn
            {:ok, _, _, known, passed, margins} = result, {_, c, _} ->
              {:ok, known, passed, margins, fn -> evidence.(result, elem(configs, c)) end}

            error, _ ->
              error
          end)

        :elixir ->
          table = prepared_states(states, hd(sessions).scene)

          Enum.map(work, fn {s, c, p} ->
            with {:ok, current} <- elem(table, s),
                 {:ok, prior} <- if(p != nil, do: elem(table, p), else: {:ok, nil}) do
              reference.(current, prior, elem(configs, c))
            end
          end)
      end

    producer = if backend == {:native, 9}, do: :rust, else: :elixir

    Enum.with_index(results, fn result, index ->
      case result do
        {:ok, known, passed, margins, evidence} ->
          item = %{
            index: index,
            status: :ok,
            backend: producer,
            known: known,
            passed: passed,
            margins: margins
          }

          if MapSet.member?(requested, index),
            do: Map.put(item, :evidence, evidence.()),
            else: item

        {:error, reason} ->
          %{
            index: index,
            status: reason,
            backend: producer,
            known: 0,
            passed: 0,
            margins: <<0::576>>
          }
      end
    end)
  end

  defp prepared_states(states, scene),
    do: states |> Enum.map(&pack_state(&1, scene)) |> List.to_tuple()

  def pack_state(state, scene) do
    with {:ok, env} <- SphericalScene.environment_at(scene, state, :position) do
      {x, y, z} = SphericalScene.fixed(env, state.position_km)
      {sx, sy, sz} = SphericalScene.fixed(env, env.sun_direction)
      {{a, b, c}, {d, e, f}, {g, h, i}} = env.to_fixed

      {:ok,
       floats([
         x,
         y,
         z,
         sx,
         sy,
         sz,
         Orbital.Foundation.Epoch.to_seconds(state.epoch),
         a,
         b,
         c,
         d,
         e,
         f,
         g,
         h,
         i
       ])}
    end
  end

  def pack_site(session) do
    {{ux, uy, uz}, {gx, gy, gz}, radius} = session.prepared_site

    floats([
      ux,
      uy,
      uz,
      gx,
      gy,
      gz,
      radius,
      :math.tan(SphericalScene.radians(session.solar_angle) / 2),
      session.solar_flux,
      session.area,
      session.reflectivity,
      session.transmission,
      session.min_elevation,
      session.solar_angle / 2,
      session.bias_slope,
      session.max_sun_elevation,
      session.max_incidence,
      session.max_rate,
      session.dimension,
      session.target_radius
    ])
  end

  defp floats(values), do: for(v <- values, into: <<>>, do: <<v::float-64>>)

  def evaluate(states, sessions, work) do
    {state_bytes, sites, indices, prepared} = pack_batch(states, sessions, work)
    decode_batch(dispatch(state_bytes, sites, indices), work, prepared)
  end

  def pack_batch(states, sessions, work) do
    scene = hd(sessions).scene
    packed = prepared_states(states, scene)

    states =
      for row <- Tuple.to_list(packed), into: <<>> do
        case row do
          {:ok, bytes} -> bytes
          {:error, _} -> <<0::1024>>
        end
      end

    sites = IO.iodata_to_binary(Enum.map(sessions, &pack_site/1))
    indices = for {s, site, p} <- work, into: <<>>, do: <<s::32, site::32, p || @none::32>>
    {states, sites, indices, packed}
  end

  def decode_batch(results, work, packed) do
    rows = for <<row::binary-size(245) <- results>>, do: row

    Enum.zip_with(rows, work, fn
      <<1, _::binary>>, {s, _, _} -> error(elem(packed, s), :invalid_current_geometry)
      <<2, _::binary>>, {_, _, p} -> error(elem(packed, p), :invalid_prior_geometry)
      row, _ -> decode(row)
    end)
  end

  def one(state, prior, session) do
    with {:ok, current} <- pack_state(state, session.scene),
         {:ok, previous} <- if(prior, do: pack_state(prior, session.scene), else: {:ok, <<>>}) do
      index = if prior, do: 1, else: @none
      dispatch(current <> previous, pack_site(session), <<0::32, 0::32, index::32>>) |> decode()
    end
  end

  defp decode(<<1, _::binary>>), do: {:error, :invalid_current_geometry}
  defp decode(<<2, _::binary>>), do: {:error, :invalid_prior_geometry}
  defp decode(<<3, _::binary>>), do: {:error, :invalid_site_geometry}

  defp decode(
         <<0, known::16, passed::16, geometry::binary-size(160), rate::float-64, margins::binary>>
       ) do
    {:ok, geometry, if(Bitwise.band(known, 128) != 0, do: rate), known, passed, margins}
  end

  def dispatch(states, sites, <<_::96>> = work), do: KernelV9.evaluate_one(states, sites, work)

  def dispatch(states, sites, work),
    do: Orbital.Reflector.Models.Illumination.Batch.run_indexed(states, sites, work)

  defp error({:error, _} = error, _), do: error
  defp error({:ok, _}, reason), do: {:error, reason}
end
