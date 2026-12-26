defmodule Orbital.MissionAnalysis.Resource.Generation.SolarArray.Shadow do
  @moduledoc false
  alias Orbital.Foundation.{Arguments, Vector3}
  alias Vector3, as: V
  alias Orbital.Astro.EarthOrientation.Matrix
  alias __MODULE__.Polygon

  def prepare(c, panels, drives) do
    rule = c["group_illumination"]
    check(rule in ~w(minimum_cell area_average), "group illumination")
    check(is_list(c["structure"]) and length(c["structure"]) <= 32, "structure")

    frames =
      Map.new(Enum.zip(c["panels"], panels), fn {p, panel} ->
        check(panel.id != "body" and panel.normal != :unknown and is_number(panel.area), "panel")
        u = unit(p["in_plane_body"])
        perpendicular(u, panel.normal)

        joints =
          if d = drives[panel.id] do
            Enum.zip_with(d.joints, p["drive"]["joints"], fn j, raw ->
              {j.axis, point(raw["pivot_body_m"])}
            end)
          else
            []
          end

        {panel.id,
         %{
           o: point(p["origin_body_m"]),
           axes: {u, V.cross(panel.normal, u), panel.normal},
           joints: joints
         }}
      end)

    objects =
      Enum.map(c["structure"], fn m ->
        check(
          is_map(m) and (m["frame"] == "body" or is_map_key(frames, m["frame"])),
          "structure frame"
        )

        {Arguments.id!(m["id"]), m["frame"], shape(m)}
      end)

    check(
      length(Enum.uniq_by(objects, &elem(&1, 0))) == length(objects),
      "duplicate structure id"
    )

    plates = for p <- c["panels"], do: {p["id"], plate(rect(p["outline_m"]))}

    check(
      Enum.sum(for p <- c["panels"], s <- p["strings"], do: s["count"]) <= 64,
      "installed string count"
    )

    receivers =
      for p <- c["panels"] do
        id = p["id"]
        outline = rect(p["outline_m"])
        strings = Enum.map(p["strings"], &layout/1)
        rects = for copies <- strings, copy <- copies, {r, _, _, _} <- copy, do: r
        validate_rects(rects, outline, p["area_m2"])

        solids =
          for({_, frame, {edges, _}} <- objects, do: {frame, edges}) ++
            Enum.reject(plates, &(elem(&1, 0) == id))

        {fixed, moving} =
          Enum.split_with(solids, fn {frame, _} ->
            frame == id or
              (frames[id].joints == [] and (frame == "body" or frames[frame].joints == []))
          end)

        static = Enum.map(fixed, &local(&1, id, frames)) |> Enum.reject(&(&1 == []))

        %{
          id: id,
          strings: strings,
          fixed: static,
          moving: moving,
          rects: rects,
          bounds: bounds(rects)
        }
      end

    cylinders = for {id, _, {_, info}} <- objects, info, do: Map.put(info, "id", id)
    %{frames: frames, receivers: receivers, rule: rule, cylinders: cylinders}
  end

  defp check(true, _), do: :ok
  defp check(_, name), do: raise(ArgumentError, "invalid solar #{name}")

  defp numbers(xs, n) do
    check(is_list(xs) and length(xs) == n, "geometry dimensions")
    Enum.map(xs, &Arguments.number!(&1, "metres", -1.0e4, 1.0e4))
  end

  defp point(xs), do: List.to_tuple(numbers(xs, 3))

  defp unit(xs) do
    v = point(xs)
    check(abs(V.norm(v) - 1) < 1.0e-10, "unit direction")
    Arguments.unit!(v, "direction")
  end

  defp perpendicular(a, b), do: check(abs(V.dot(a, b)) < 1.0e-10, "orthogonal axes")

  defp rect(xs) do
    [a, b, c, d] = numbers(xs, 4)
    check(a < c and b < d, "rectangle")
    {a, b, c, d}
  end

  defp layout(s) do
    [du, dv] = numbers(s["copy_pitch_m"], 2)
    grid = s["cell_grid"]

    check(
      match?([a, b] when is_integer(a) and is_integer(b) and a > 0 and b > 0, grid) and
        Enum.product(grid) == s["cells_per_group"],
      "cell grid"
    )

    [nu, nv] = grid

    check(
      is_list(s["groups_m"]) and length(s["groups_m"]) == length(s["mask"]),
      "group rectangles"
    )

    for k <- 0..(s["count"] - 1) do
      for {r, m} <- Enum.zip(s["groups_m"], s["mask"]) do
        {a, b, c, d} = rect(r)
        {{a + k * du, b + k * dv, c + k * du, d + k * dv}, nu, nv, m * 1.0}
      end
    end
  end

  defp bounds([r | rs]),
    do:
      Enum.reduce(rs, r, fn {a, b, c, d}, {x, y, z, w} ->
        {min(a, x), min(b, y), max(c, z), max(d, w)}
      end)

  defp validate_rects(rs, {x, y, z, w}, area) do
    Enum.reduce(rs, [], fn {a, b, c, d} = r, prev ->
      check(
        a >= x - 1.0e-12 and b >= y - 1.0e-12 and c <= z + 1.0e-12 and d <= w + 1.0e-12 and c > a and
          d > b,
        "group outside panel"
      )

      check(
        not Enum.any?(prev, fn {i, j, k, l} ->
          min(k, c) - max(i, a) > 1.0e-12 and min(l, d) - max(j, b) > 1.0e-12
        end),
        "overlapping groups"
      )

      [r | prev]
    end)

    check(Enum.sum_by(rs, &Polygon.area/1) <= area * (1 + 1.0e-12), "active area")
  end

  defp shape(%{"shape" => kind} = m) when kind in ["box", "plate"] do
    Arguments.fields!(m, ~w(id frame shape center_m axes size_m), "obstruction")
    check(match?([_, _], m["axes"]), "axes")
    [u, v] = Enum.map(m["axes"], &unit/1)
    perpendicular(u, v)
    dims = numbers(m["size_m"], if(kind == "box", do: 3, else: 2))
    check(Enum.all?(dims, &(&1 > 0)), "size")
    [a, b | h] = dims
    o = point(m["center_m"])

    ring =
      for {x, y} <- corners({-a / 2, -b / 2, a / 2, b / 2}),
          do: V.add(o, V.add(V.scale(u, x), V.scale(v, y)))

    edges =
      case h do
        [] ->
          loop(ring)

        [height] ->
          z = V.scale(V.cross(u, v), height)
          prism(Enum.map(ring, &V.subtract(&1, V.scale(z, 0.5))), z)
      end

    {edges, nil}
  end

  defp shape(%{"shape" => "cylinder"} = m) do
    Arguments.fields!(
      Map.delete(m, "max_radial_excess_m"),
      ~w(id frame shape base_m axis length_m radius_m),
      "cylinder"
    )

    n = unit(m["axis"])
    o = point(m["base_m"])
    [r, h] = numbers([m["radius_m"], m["length_m"]], 2)
    check(r > 0 and h > 0, "cylinder dimensions")

    u =
      Arguments.unit!(
        V.cross(n, if(abs(elem(n, 0)) < 0.8, do: {1, 0, 0}, else: {0, 1, 0})),
        "axis"
      )

    v = V.cross(n, u)

    tolerance =
      case Map.fetch(m, "max_radial_excess_m") do
        :error ->
          1.0e-4

        {:ok, value} ->
          excess = Arguments.number!(value, "max_radial_excess_m", 0, 0.1 * r)
          check(excess > 0, "cylinder radial excess")
          excess
      end

    count =
      Enum.find([16, 32, 64, 128], 256, fn k -> r / :math.cos(:math.pi() / k) - r <= tolerance end)

    radius = r / :math.cos(:math.pi() / count)

    ring =
      for i <- 0..(count - 1) do
        t = 2 * :math.pi() * i / count
        V.add(o, V.add(V.scale(u, radius * :math.cos(t)), V.scale(v, radius * :math.sin(t))))
      end

    {prism(ring, V.scale(n, h)), %{"sides" => count, "radial_excess_m" => radius - r}}
  end

  defp shape(_), do: raise(ArgumentError, "invalid obstruction shape")
  defp corners({a, b, c, d}), do: [{a, b}, {c, b}, {c, d}, {a, d}]
  defp plate(r), do: loop(for {x, y} <- corners(r), do: {x, y, 0.0})
  defp loop([a | xs] = ring), do: Enum.zip(ring, xs ++ [a])

  defp prism(ring, z) do
    top = Enum.map(ring, &V.add(&1, z))
    loop(ring) ++ loop(top) ++ Enum.zip(ring, top)
  end

  defp pose(%{joints: []} = f, _), do: f

  defp pose(f, angles) do
    List.foldr(Enum.zip(f.joints, angles), f, fn {{axis, pivot}, angle}, frame ->
      t = angle * (:math.pi() / 180)
      c = :math.cos(t)
      s = :math.sin(t)

      rotate = fn v ->
        V.add(
          V.add(V.scale(v, c), V.scale(V.cross(axis, v), s)),
          V.scale(axis, V.dot(axis, v) * (1 - c))
        )
      end

      %{
        frame
        | o: V.add(pivot, rotate.(V.subtract(frame.o, pivot))),
          axes: frame.axes |> Tuple.to_list() |> Enum.map(rotate) |> List.to_tuple()
      }
    end)
  end

  defp local({frame, edges}, id, frames) do
    f = frames[id]

    transform = fn p ->
      if frame == id do
        p
      else
        body =
          if frame == "body",
            do: p,
            else: V.add(frames[frame].o, Matrix.rotate(Matrix.transpose(frames[frame].axes), p))

        Matrix.rotate(f.axes, V.subtract(body, f.o))
      end
    end

    Polygon.front(edges, transform)
  end

  def project(scene, sun, angles) do
    frames =
      if map_size(angles) == 0,
        do: scene.frames,
        else: Map.new(scene.frames, fn {id, f} -> {id, pose(f, angles[id])} end)

    for p <- scene.receivers do
      direction = Matrix.rotate(frames[p.id].axes, sun)

      if elem(direction, 2) > 1.0e-12 do
        for vertices <- p.fixed ++ Enum.map(p.moving, &local(&1, p.id, frames)),
            polygon = Polygon.project(vertices, direction),
            polygon != [],
            do: polygon
      else
        []
      end
    end
  end

  def drive!(%{"joints" => js} = drive) when is_list(js) do
    %{
      drive
      | "joints" =>
          Enum.map(js, fn j ->
            check(is_map(j), "joint")
            point(j["pivot_body_m"])
            Map.delete(j, "pivot_body_m")
          end)
    }
  end

  def drive!(_), do: raise(ArgumentError, "invalid drive")

  def limits(scene) do
    bound = if scene.rule == "minimum_cell", do: "lower", else: "upper"

    [
      "Point-Sun parallel rays, achieved hinges, opaque outlines. Cells tile each group without gaps. #{scene.rule} is a regulated interval #{bound} bound within the cell envelope, never a reserve guarantee. No drive loads or shading of absorbed thermal sunlight.",
      "Panel entry and exit exclude gaps and coplanar plates. Short grazes may be missed. Grazing incidence, interpenetration and discontinuous pointing are outside the model."
    ] ++
      Enum.map(scene.cylinders, fn c ->
        "#{c["id"]}: #{c["sides"]} sides, radial excess #{c["radial_excess_m"]} m"
      end)
  end

  def flags(scene, sun, angles) do
    Enum.zip_with(scene.receivers, project(scene, sun, angles), fn p, polys ->
      polys != [] and Enum.any?(p.rects, &Polygon.shadowed?(&1, polys))
    end)
  end

  def apply_masks(scene, sun, rows, electrical, visible \\ true) do
    angles = for row <- rows, row["drive"], into: %{}, do: {row["id"], row["drive"]["angles_deg"]}

    projected =
      if visible, do: project(scene, sun, angles), else: List.duplicate([], length(rows))

    {panels, patterns} =
      Enum.zip_with([scene.receivers, projected, rows], fn [receiver, polys, row] ->
        copies =
          for {strings, i} <- Enum.with_index(receiver.strings),
              {copy, k} <- Enum.with_index(strings) do
            groups =
              for {rect, _, _, mask} = group <- copy do
                {mean, low} = Polygon.fractions(group, polys)
                effective = mask * if(scene.rule == "minimum_cell", do: low, else: mean)

                %{
                  "area_fraction" => mean,
                  "minimum_cell_fraction" => low,
                  "effective_mask" => effective,
                  "area_m2" => Polygon.area(rect)
                }
              end

            %{"string_index" => i, "copy_index" => k, "groups" => groups}
          end

        groups = Enum.flat_map(copies, & &1["groups"])

        lit =
          Enum.sum_by(groups, &(&1["area_fraction"] * &1["area_m2"])) /
            Enum.sum_by(groups, & &1["area_m2"])

        panel =
          Map.merge(row, %{
            "shadowed" => Enum.any?(groups, &(&1["area_fraction"] < 1)),
            "active_lit_fraction" => lit,
            "string_copies" => copies
          })

        {panel,
         Enum.group_by(copies, & &1["string_index"], fn copy ->
           Enum.map(copy["groups"], & &1["effective_mask"])
         end)}
      end)
      |> Enum.unzip()

    channels =
      for ch <- electrical.channels do
        strings =
          Enum.flat_map(ch.strings, fn s ->
            masks = Enum.at(patterns, s.panel)[s.index]
            counts = Enum.frequencies(masks)

            for mask <- Enum.uniq(masks) do
              n = s.cells

              if Enum.all?(mask, &(&1 == hd(mask))) do
                %{
                  s
                  | groups: [{n * length(mask), hd(mask)}],
                    count: counts[mask],
                    r: s.harness + n * length(mask) * electrical.cell.rs,
                    rs: 0.0
                }
              else
                %{
                  s
                  | groups: Enum.map(mask, &{n, &1}),
                    count: counts[mask],
                    r: s.harness,
                    rs: electrical.cell.rs
                }
              end
            end
          end)

        %{ch | strings: strings}
      end

    {panels, %{electrical | channels: channels}}
  end
end
