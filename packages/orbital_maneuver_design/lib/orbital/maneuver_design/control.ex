defmodule Orbital.ManeuverDesign.Control do
  @moduledoc "A bounded physical control. Epoch and start are seconds from scenario start."
  alias Orbital.Foundation.{Arguments, Epoch, Vector3}
  alias Orbital.Foundation.Maneuver.{FiniteBurn, ImpulsiveBurn}
  @enforce_keys [:burn_id, :parameter, :scale, :lower, :upper, :max_step]
  defstruct @enforce_keys
  @dv [:dv_1, :dv_2, :dv_3]
  @dirs [:dir_1, :dir_2, :dir_3]
  @point [:point_u, :point_v]
  @fields %{duration: :duration_s, thrust: :thrust_n}

  def prepare(controls, scenario) do
    keys = Enum.map(controls, &{&1.burn_id, &1.parameter})
    burns = Map.new(scenario.maneuvers, &{&1.id, &1})
    origin = scenario.initial_state.epoch

    cond do
      controls == [] or Enum.uniq(keys) != keys ->
        {:error, :invalid_controls}

      not Enum.all?(controls, fn c -> valid?(c, burns[c.burn_id]) end) ->
        {:error, :invalid_control}

      true ->
        x = Enum.map(controls, &initial(&1, burns[&1.burn_id], origin))

        selectors =
          Enum.flat_map(keys, fn {id, p} ->
            Enum.map(if(p in @point, do: @dirs, else: [p]), &{:maneuver, id, &1})
          end)
          |> Enum.uniq()

        cond do
          length(selectors) > 16 ->
            {:error, :selector_limit}

          Enum.any?(Enum.zip(controls, x), fn {c, y} -> y < c.lower or y > c.upper end) ->
            {:error, :seed_outside_bounds}

          true ->
            {:ok, x, selectors}
        end
    end
  end

  defp valid?(%__MODULE__{} = c, burn) do
    Enum.all?([c.scale, c.lower, c.upper, c.max_step], &Arguments.finite_number?/1) and
      c.scale > 0 and c.max_step > 0 and c.upper > c.lower and
      ((is_struct(burn, ImpulsiveBurn) and c.parameter in [:epoch | @dv]) or
         (is_struct(burn, FiniteBurn) and c.parameter in [:start, :duration, :thrust | @point]))
  end

  defp valid?(_, _), do: false

  defp initial(%{parameter: p}, b, e) when p in [:start, :epoch],
    do: b.epoch.seconds_since_j2000 - e.seconds_since_j2000

  defp initial(%{parameter: p}, b, _) when p in @dv,
    do: elem(b.delta_v_km_s, Enum.find_index(@dv, &(&1 == p)))

  defp initial(%{parameter: p}, _, _) when p in @point, do: 0.0
  defp initial(%{parameter: p}, b, _), do: Map.fetch!(b, @fields[p])

  def apply_values(s, controls, x, selectors) do
    values =
      Enum.zip(controls, x)
      |> Enum.group_by(fn {c, _} -> c.burn_id end, fn {c, y} -> {c.parameter, y} end)

    {burns, partials} =
      Enum.map_reduce(s.maneuvers, %{}, fn b, acc ->
        edits = Map.new(Map.get(values, b.id, []))

        changed =
          Enum.reduce(edits, b, fn
            {p, y}, b when p in [:start, :epoch] ->
              %{b | epoch: Epoch.shift(s.initial_state.epoch, y)}

            {p, y}, b when p in @dv ->
              %{b | delta_v_km_s: put_elem(b.delta_v_km_s, Enum.find_index(@dv, &(&1 == p)), y)}

            {p, _}, b when p in @point ->
              b

            {p, y}, b ->
              Map.replace!(b, @fields[p], y)
          end)

        if Map.has_key?(edits, :point_u) or Map.has_key?(edits, :point_v) do
          n = unit(b.direction)
          ref = if abs(elem(n, 0)) < 0.8, do: {1, 0, 0}, else: {0, 1, 0}
          u = unit(Vector3.cross(n, ref))
          v = Vector3.cross(n, u)
          # Direction law normalizes this raw vector; its partials already
          # differentiate that normalization.
          d =
            n
            |> Vector3.add(Vector3.scale(u, Map.get(edits, :point_u, 0)))
            |> Vector3.add(Vector3.scale(v, Map.get(edits, :point_v, 0)))

          {%{changed | direction: d}, Map.put(acc, b.id, %{point_u: u, point_v: v})}
        else
          {changed, acc}
        end
      end)

    columns =
      Enum.map(controls, fn c ->
        Enum.map(selectors, fn {:maneuver, id, p} ->
          cond do
            id != c.burn_id ->
              0.0

            p == c.parameter ->
              1.0

            c.parameter in @point and p in @dirs ->
              elem(partials[id][c.parameter], Enum.find_index(@dirs, &(&1 == p)))

            true ->
              0.0
          end
        end)
      end)

    {%{s | maneuvers: burns}, columns}
  end

  defp unit(v), do: Vector3.scale(v, 1 / Vector3.norm(v))
end
