defmodule Orbital.Conjunction.Avoidance.Rescreen do
  @moduledoc false
  alias Orbital.Conjunction.Avoidance.Arc
  alias Orbital.Conjunction.CloseApproach
  alias Orbital.Artifact.Encoding

  def track(%{catalog: nil}, _), do: nil
  def track(_, nil), do: nil

  def track(c, arc) do
    for {a, b} <- Tuple.to_list(c.catalog.grid) do
      source = if a < arc.offset, do: c.primary, else: arc
      x = Arc.state(source, a)
      y = Arc.state(source, b, :left)

      CloseApproach.segment(
        {x.position_km, x.velocity_km_s},
        {y.position_km, y.velocity_km_s},
        b - a
      )
    end
    |> List.to_tuple()
  end

  def apply(%{catalog: nil}, rows), do: {%{status: :not_requested}, Enum.map(rows, &elem(&1, 0))}

  def apply(c, rows) do
    cat = c.catalog
    nominal = track(c, c.primary)
    survivors = CloseApproach.cull(cat, nominal, for({_, track} <- rows, track != nil, do: track))

    info = %{
      status: :screened,
      scope:
        "Geometric sphere hits for subsequent risk assessment. Ellipsoid membership only at Euclidean TCA.",
      objects: length(cat.ids),
      samples: cat.m,
      radius_km: cat.radius,
      ellipsoid_km: cat.axes,
      horizon_s: {elem(elem(cat.grid, 0), 0), elem(elem(cat.grid, cat.m - 2), 1)},
      states_sha256: Encoding.sha256_hex(cat.states),
      status_sha256: Encoding.sha256_hex(cat.status),
      breaks_sha256: Encoding.content_digest(Encoding.encode_value(Enum.sort(cat.breaks))),
      grid_sha256: Encoding.content_digest(Encoding.encode_value({cat.ids, cat.grid})),
      coverage_gaps: survivors.coverage_gaps,
      surviving_intervals: length(survivors.intervals),
      nominal: CloseApproach.screen(cat, nominal, survivors)
    }

    info =
      if cat.selection do
        Map.put(info, :selection_sha256, Encoding.content_digest(cat.selection))
      else
        info
      end

    results =
      for {row, track} <- rows do
        if track,
          do: Map.put(row, :screen, CloseApproach.screen(cat, track, survivors)),
          else: row
      end

    {info, results}
  end
end
