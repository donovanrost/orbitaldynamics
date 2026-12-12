defmodule Orbital.Astro.Propagators.BurnDynamics do
  @moduledoc false
  alias Orbital.Foundation.Frame
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Astro.Propagators.ManeuverPlan

  @zero {0.0, 0.0, 0.0}

  # Express local components in the common (u, n × u, n) basis.
  defp components(:vnc, {x, y, z}), do: {x, -z, y}
  defp components(:lvlh, {x, y, z}), do: {-z, x, -y}
  defp components(_, xyz), do: xyz

  defp basis(axes, r, v) do
    first = if axes in [:tnw, :vnc], do: v, else: r
    h = V.cross(r, v)

    with lu when lu > 0 <- V.norm(first), ln when ln > 0 <- V.norm(h) do
      u = V.scale(first, 1 / lu)
      n = V.scale(h, 1 / ln)
      {u, n, V.cross(n, u), lu, ln}
    else
      _ -> throw({:maneuver_error, :degenerate_orbit})
    end
  end

  defp rotate(nil, _, x), do: x

  defp rotate({u, n, w, _, _}, axes, x) do
    {a, b, c} = components(axes, x)
    V.add(V.add(V.scale(u, a), V.scale(w, b)), V.scale(n, c))
  end

  defp frame(axes, _, _) when axes == :inertial or is_struct(axes, Frame), do: nil
  defp frame(axes, r, v), do: basis(axes, r, v)

  defp unit_derivative(u, length, dx),
    do: V.scale(V.subtract(dx, V.scale(u, V.dot(u, dx))), 1 / length)

  defp derivative(nil, _, _, _, _, _, _), do: @zero

  defp derivative({u, n, _, lu, ln}, axes, x, r, v, dr, dv) do
    du = unit_derivative(u, lu, if(axes in [:vnc, :tnw], do: dv, else: dr))
    dn = unit_derivative(n, ln, V.add(V.cross(dr, v), V.cross(r, dv)))
    dw = V.add(V.cross(dn, u), V.cross(n, du))
    {a, b, c} = components(axes, x)
    V.add(V.add(V.scale(du, a), V.scale(dw, b)), V.scale(dn, c))
  end

  # Bind each prepared model once. The segment closure scales both the nominal
  # acceleration and the state Jacobian, adding the mass source to control columns.
  def mass_dynamics(forces, selectors, compile) do
    indexed = Enum.with_index(forces)

    groups =
      Enum.group_by(indexed, fn {{m, p}, _} ->
        if function_exported?(m, :reference_mass_kg, 1), do: m.reference_mass_kg(p)
      end)

    Enum.reduce_while(groups, [], fn {ref, group}, acc ->
      indices = Enum.map(group, &elem(&1, 1))

      # Every group returns the full column layout. Columns belonging to other
      # force groups receive only the homogeneous state derivative here.
      local =
        selectors
        |> Enum.with_index()
        |> Enum.map(fn
          {{:force, i, name}, column} ->
            case Enum.find_index(indices, &(&1 == i)) do
              nil -> {:maneuver, column, :unused}
              j -> {:force, j, name}
            end

          {p, _} ->
            p
        end)

      case compile.(Enum.map(group, &elem(&1, 0)), local) do
        {:ok, fun, _} -> {:cont, [{ref, fun} | acc]}
        err -> {:halt, err}
      end
    end)
    |> case do
      calls when is_list(calls) ->
        {:ok, {:mass_dynamics, fn s -> combine(calls, s, selectors) end}}

      err ->
        err
    end
  end

  defp combine(calls, s, selectors) do
    [first | rest] =
      Enum.map(calls, fn
        {nil, f} ->
          f

        {ref, f} ->
          fn t, r, v ->
            case f.(t, r, v) do
              {:error, _} = err ->
                err

              a ->
                m = ManeuverPlan.mass_at(s, t)
                k = ref / m

                case a do
                  [acc | cols] ->
                    base = V.scale(acc, k)
                    {phi, params} = Enum.split(cols, 6)
                    dm = ManeuverPlan.mass_partials(s, t)

                    sources =
                      Enum.zip_with(params, selectors, fn col, p ->
                        V.add(V.scale(col, k), V.scale(base, -Map.get(dm, p, 0) / m))
                      end)

                    [base | Enum.map(phi, &V.scale(&1, k)) ++ sources]

                  _ ->
                    V.scale(a, k)
                end
            end
          end
      end)

    Enum.reduce(rest, first, fn f, prev ->
      fn t, r, v ->
        with a when is_list(a) or tuple_size(a) == 3 <- prev.(t, r, v),
             b when is_list(b) or tuple_size(b) == 3 <- f.(t, r, v) do
          if is_list(a), do: Enum.zip_with(a, b, &V.add/2), else: V.add(a, b)
        end
      end
    end)
  end

  def segment({:known_breaks, rhs, callbacks}, s, params),
    do: {:known_breaks, segment(rhs, s, params), callbacks}

  def segment({rhs, switches}, s, params) when is_list(switches),
    do: {segment(rhs, s, params), switches}

  def segment({:mass_dynamics, build}, s, params), do: segment(build.(s), s, params)
  def segment(rhs, %{burn: nil}, _), do: rhs

  def segment(rhs, s, params) do
    b = s.burn
    norm = V.norm(b.direction)
    d = V.scale(b.direction, 1 / norm)

    fn t, rs, vs ->
      case rhs.(t, rs, vs) do
        {:error, _} = error ->
          error

        base ->
          mass = ManeuverPlan.mass_at(s, t)
          k = b.thrust_n / (1000 * mass)

          case {rs, vs} do
            {[r | dr], [v | dv]} ->
              basis = frame(b.axes, r, v)
              u = rotate(basis, b.axes, d)
              [a | cols] = base

              gradients =
                Enum.zip_with(dr, dv, fn x, y ->
                  V.scale(derivative(basis, b.axes, d, r, v, x, y), k)
                end)

              {phi, sens} = Enum.split(Enum.zip_with(cols, gradients, &V.add/2), 6)
              dm = ManeuverPlan.mass_partials(s, t)

              sens =
                Enum.zip_with(sens, params, fn col, p ->
                  scale =
                    -k * Map.get(dm, p, 0.0) / mass +
                      if(p == {:maneuver, b.id, :thrust}, do: 1 / (1000 * mass), else: 0)

                  delta = direction_column(p, b.id, d, norm)
                  V.add(V.add(col, V.scale(u, scale)), V.scale(rotate(basis, b.axes, delta), k))
                end)

              [V.add(a, V.scale(u, k)) | phi ++ sens]

            {r, v} ->
              V.add(base, V.scale(rotate(frame(b.axes, r, v), b.axes, d), k))
          end
      end
    end
  end

  defp direction_column({:maneuver, id, name}, id, d, norm)
       when name in [:dir_1, :dir_2, :dir_3] do
    unit_derivative(d, norm, axis(name))
  end

  defp direction_column(_, _, _, _), do: @zero
  defp axis(n) when n in [:dv_1, :dir_1], do: {1.0, 0.0, 0.0}
  defp axis(n) when n in [:dv_2, :dir_2], do: {0.0, 1.0, 0.0}
  defp axis(n) when n in [:dv_3, :dir_3], do: {0.0, 0.0, 1.0}

  def jump({r, v}, {:impulse, b}, _) when is_tuple(r) do
    {r, V.add(v, rotate(frame(b.axes, r, v), b.axes, b.delta_v_km_s))}
  end

  def jump({[r | dr], [v | dv]}, {:impulse, b}, params) do
    f = frame(b.axes, r, v)

    changes =
      Enum.zip_with(dr, dv, fn x, y -> derivative(f, b.axes, b.delta_v_km_s, r, v, x, y) end)

    {phi, sens} = Enum.split(Enum.zip_with(dv, changes, &V.add/2), 6)
    id = b.id

    sens =
      Enum.zip_with(sens, params, fn
        x, {:maneuver, ^id, n} when n in [:dv_1, :dv_2, :dv_3] ->
          V.add(x, rotate(f, b.axes, axis(n)))

        x, _ ->
          x
      end)

    {[r | dr], [V.add(v, rotate(f, b.axes, b.delta_v_km_s)) | phi ++ sens]}
  end

  def jump(y, _, _), do: y

  def timing(y, _, _, _, _, _, []), do: y

  def timing({[r | rs], [v | vs]} = y, old, actions, t, left, right, params) do
    [action | _] = actions
    {kind, b} = action
    id = b.id

    names =
      case kind do
        :impulse -> [:epoch]
        :start -> [:start]
        :stop -> [:start, :duration]
      end

    indices = for {{:maneuver, ^id, name}, i} <- Enum.with_index(params, 6), name in names, do: i

    if indices == [] do
      y
    else
      {[r0 | _], [v0 | _]} = old
      a0 = primary_acc(left, t, old)
      a1 = primary_acc(right, t, y)

      j =
        if kind == :impulse,
          do: derivative(frame(b.axes, r0, v0), b.axes, b.delta_v_km_s, r0, v0, v0, a0),
          else: @zero

      dr = V.subtract(v0, v)
      dv = V.add(V.subtract(a0, a1), j)

      {[r | Enum.reduce(indices, rs, fn i, cols -> List.update_at(cols, i, &V.add(&1, dr)) end)],
       [v | Enum.reduce(indices, vs, fn i, cols -> List.update_at(cols, i, &V.add(&1, dv)) end)]}
    end
  end

  defp primary_acc({:known_breaks, rhs, _}, t, y), do: primary_acc(rhs, t, y)
  defp primary_acc({rhs, _}, t, y), do: primary_acc(rhs, t, y)

  defp primary_acc(rhs, t, {r, v}) do
    case rhs.(t, r, v) do
      [a | _] -> a
      {:error, reason} -> throw({:maneuver_error, reason})
    end
  end
end
