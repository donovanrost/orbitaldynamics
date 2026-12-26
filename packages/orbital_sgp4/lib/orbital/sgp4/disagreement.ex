defmodule Orbital.Sgp4.Disagreement do
  @moduledoc """
  Compare two linked catalog primaries at a physical instant inside the overlay.
  Differences are right minus left. The default frame is TEME. Pass `:frame` and
  `:policy` as for Batch.grid/2. RTN is a projection onto the left state's axes.
  """
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.OrbitData.Catalog
  alias Catalog.{Links, Elements, CovariancePolicy}
  alias Orbital.Sgp4.Batch

  @frames [Frame.teme(), Frame.gcrf(), Frame.earth_inertial_j2000()]

  def compare(%Links{snapshot: s} = l, left, right, t, opts \\ []) do
    with true <-
           (Keyword.keyword?(opts) and Keyword.keys(opts) -- [:frame, :policy] == []) or
             {:error, :invalid_options},
         frame = Keyword.get(opts, :frame, Frame.teme()),
         true <- frame in @frames or {:error, :invalid_comparison_frame},
         true <- Links.contains?(l, t) or {:error, :outside_window},
         {:ok, a} <- Catalog.row(s, left),
         {:ok, b} <- Catalog.row(s, right),
         true <-
           (a != b and Links.component_id(l, a) == Links.component_id(l, b)) or
             {:error, :not_linked},
         {:ok, tai} <- Epoch.convert(t, :tai) do
      x = Catalog.entry(s, a)
      y = Catalog.entry(s, b)
      {:ok, p} = CovariancePolicy.parse(%{"model" => "require_supplied"})

      {:ok,
       %{
         left: left,
         right: right,
         at: tai,
         frame: frame,
         selection: Links.selection_binding(l),
         reasons: Links.Components.reasons(l.components, Links.component_id(l, a)),
         epochs: %{
           left: {kind(x), x.tai_epoch},
           right: {kind(y), y.tai_epoch},
           delta_s: Epoch.diff(y.tai_epoch, x.tai_epoch)
         },
         metadata: differences(metadata(x), metadata(y)),
         state: states(s, a, b, x, y, tai, frame, opts[:policy]),
         covariance: covariance(supplied(x, p, tai), supplied(y, p, tai))
       }}
    else
      :error -> {:error, :unknown_primary}
      error -> error
    end
  end

  defp kind(%{orbit: {:ephemeris, _}}), do: :creation
  defp kind(%{orbit: {:sgp4, _}}), do: :elements
  defp kind(_), do: :state

  defp metadata(%{format: fmt, orbit: orbit, aliases: aliases}) do
    fields =
      case orbit do
        {:sgp4, e} ->
          %{
            name: e.object_name,
            designator: e.international_designator,
            classification: e.classification,
            frames: [Frame.teme()]
          }

        {:ephemeris, e} ->
          %{
            designator: e.object_id,
            frames: Enum.uniq_by(Tuple.to_list(e.segments), & &1.frame) |> Enum.map(& &1.frame)
          }

        {:state, v} ->
          %{
            frames: [v.frame],
            designator: List.first(aliases) |> then(fn id -> id && elem(id, 1) end)
          }
      end

    Map.put(fields, :format, fmt)
  end

  defp differences(a, b) do
    for k <- Enum.uniq(Map.keys(a) ++ Map.keys(b)), a[k] != b[k], into: %{}, do: {k, {a[k], b[k]}}
  end

  defp states(s, a, b, x, y, t, frame, policy) do
    rows = for {i, e} <- [{a, x}, {b, y}], kind(e) != :state, do: i

    with {:ok, states} <- propagate(s, Enum.sort(rows), t, frame, policy) do
      pv(state(x, states[a], t, frame), state(y, states[b], t, frame))
    else
      {:error, r} -> {:unavailable, r}
    end
  end

  defp propagate(_, [], _, _, _), do: {:ok, %{}}

  defp propagate(s, rows, t, frame, policy) do
    block = Elements.select(Catalog.elements(s), rows)

    with {:ok, utc} <- Epoch.convert(t, :utc),
         {:ok, g} <- Batch.grid([utc], catalog: block, frame: frame, policy: policy),
         {:ok, tile} <- Batch.propagate_catalog(block, 0..(length(rows) - 1), g) do
      {:ok, Map.new(Enum.with_index(rows), fn {row, i} -> {row, sample(tile, i)} end)}
    end
  end

  defp sample(tile, i) do
    case :binary.at(tile.status, i) do
      0 ->
        <<x::little-float-64, y::little-float-64, z::little-float-64, u::little-float-64,
          v::little-float-64, w::little-float-64>> = binary_part(tile.states, i * 48, 48)

        {:ok, {x, y, z}, {u, v, w}}

      250 ->
        :coverage_gap

      code ->
        {:batch_status, code}
    end
  end

  defp state(%{orbit: {:state, v}, tai_epoch: epoch}, _, t, frame) do
    cond do
      epoch != t -> :not_at_epoch
      v.frame != frame -> :incomparable_frames
      true -> {:ok, v.position_km, v.velocity_km_s}
    end
  end

  defp state(_, sample, _, _), do: sample

  defp pv({:ok, p, v}, {:ok, q, w}) do
    dr = V.subtract(q, p)
    dv = V.subtract(w, v)
    h = V.cross(p, v)

    rtn =
      if V.norm(h) > 0 and V.norm(p) > 0 do
        r = V.scale(p, 1 / V.norm(p))
        n = V.scale(h, 1 / V.norm(h))
        axes = [r, V.cross(n, r), n]
        project = fn d -> List.to_tuple(Enum.map(axes, &V.dot(&1, d))) end
        %{position_km: project.(dr), velocity_km_s: project.(dv)}
      else
        :degenerate_axes
      end

    %{
      position_km: dr,
      velocity_km_s: dv,
      distance_km: V.norm(dr),
      speed_km_s: V.norm(dv),
      rtn: rtn
    }
  end

  defp pv(a, b), do: {:unavailable, {status(a), status(b)}}
  defp status({:ok, _, _}), do: :ok
  defp status(reason), do: reason

  defp supplied(entry, p, t) do
    case Catalog.covariance(entry, p, t) do
      {:supplied, c} ->
        epoch = Epoch.convert!(c.epoch, :tai)

        %{
          frame: c.frame,
          epoch: epoch,
          offset_s: Epoch.diff(t, epoch),
          matrix: c.matrix,
          attached_to_mean_elements: c.attached_to_mean_elements,
          propagated: c.propagated
        }

      _ ->
        nil
    end
  end

  defp covariance(a, b) do
    info = %{left: a && Map.delete(a, :matrix), right: b && Map.delete(b, :matrix)}

    cond do
      is_nil(a) or is_nil(b) ->
        Map.put(info, :reason, :missing)

      a.offset_s != 0 or b.offset_s != 0 ->
        Map.put(info, :reason, :not_at_epoch)

      # Local orbital axes belong to different trajectories even with identical labels.
      a.frame != b.frame or a.frame in ~w(RTN RIC RSW RSW_INERTIAL RSW_ROTATING) ->
        Map.put(info, :reason, :incomparable_frames)

      true ->
        diff =
          for {x, y} <- Enum.take(Enum.zip(a.matrix, b.matrix), 3),
              do: Enum.zip_with(Enum.take(y, 3), x, &Kernel.-/2)

        Map.merge(info, %{position_km2: diff, traces_km2: {trace(a.matrix), trace(b.matrix)}})
    end
  end

  defp trace([[a | _], [_, b | _], [_, _, c | _] | _]), do: a + b + c
end
