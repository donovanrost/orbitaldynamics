defmodule Orbital.Astro.Propagators.ManeuverPlan do
  @moduledoc "Chronological maneuver boundaries and exact constant-flow mass history."
  alias Orbital.Foundation.{Epoch, Frame, Vector3}
  alias Orbital.Foundation.Maneuver.{FiniteBurn, ImpulsiveBurn}

  @g0 9.80665

  def compile(
        %{initial_state: state, maneuvers: burns, spacecraft: sc, duration_s: duration},
        parameters \\ []
      ) do
    wet = sc.dry_mass_kg + sc.propellant_mass_kg
    dm = Map.new(for {:maneuver, _, _} = p <- parameters, do: {p, 0.0})
    initial = %{time: 0.0, mass: wet, burn: nil, flow: 0.0, dm: dm}

    with {:ok, timeline} <- timeline(burns, state, duration) do
      Enum.reduce_while(timeline, {initial, [], %{}}, fn {t, group},
                                                         {previous, events, reports} ->
        mass = mass_at(previous, t)
        before = %{previous | mass: mass, time: t, dm: mass_partials(previous, t)}
        reports = account(previous, t, mass, reports)

        case boundary(group, before, reports, sc.dry_mass_kg) do
          {:ok, segment, reports} ->
            event = %{after: segment, actions: group}
            {:cont, {segment, [{t, event} | events], reports}}

          error ->
            {:halt, error}
        end
      end)
      |> case do
        {:error, _} = error ->
          error

        {_, events, reports} ->
          {:ok,
           %{
             reference_epoch: state.epoch,
             initial: initial,
             events: Enum.reverse(events),
             reports: Enum.map(burns, &Map.fetch!(reports, &1.id))
           }}
      end
    end
  rescue
    ArithmeticError -> {:error, {:invalid_scenario, :maneuvers}}
  end

  defp timeline(burns, state, duration) do
    cond do
      not Enum.all?(burns, &valid?/1) ->
        {:error, {:invalid_scenario, :maneuvers}}

      Enum.uniq_by(burns, & &1.id) != burns ->
        {:error, :duplicate_maneuver_id}

      true ->
        Enum.reduce_while(burns, [], fn burn, events ->
          case actions(burn, state, duration) do
            {:ok, additions} -> {:cont, [additions | events]}
            error -> {:halt, error}
          end
        end)
        |> case do
          {:error, _} = error ->
            error

          events ->
            timeline =
              events
              |> Enum.reverse()
              |> List.flatten()
              |> Enum.sort_by(fn {t, priority, _} -> {t, priority} end)

            {:ok,
             Enum.chunk_by(timeline, &elem(&1, 0))
             |> Enum.map(fn group -> {elem(hd(group), 0), Enum.map(group, &elem(&1, 2))} end)}
        end
    end
  end

  defp valid?(%ImpulsiveBurn{id: id, epoch: %Epoch{}, axes: f, delta_v_km_s: dv, isp_s: isp}) do
    id not in [nil, ""] and Vector3.valid?(dv) and
      (is_struct(f, Frame) or f in [:inertial, :rtn, :ric, :vnc, :tnw, :lvlh]) and
      (isp == nil or positive?(isp))
  end

  defp valid?(%FiniteBurn{id: id, epoch: %Epoch{}, axes: f, direction: d} = b) do
    id not in [nil, ""] and f in [:inertial, :rtn, :ric, :vnc, :tnw, :lvlh] and
      Vector3.valid?(d) and Vector3.norm(d) > 0 and
      Enum.all?([b.thrust_n, b.duration_s, b.isp_s], &positive?/1)
  end

  defp valid?(_), do: false
  defp positive?(n), do: Orbital.Foundation.Arguments.finite_number?(n) and n > 0

  defp actions(%{epoch: %Epoch{} = epoch} = burn, state, duration) do
    t = if epoch.scale == state.epoch.scale, do: Epoch.diff(epoch, state.epoch), else: 0.0
    stop = t + Map.get(burn, :duration_s, 0)

    cond do
      epoch.scale != state.epoch.scale ->
        {:error, {:unsupported_maneuver, :epoch_scale}}

      t < 0 or stop > duration ->
        {:error, {:unsupported_maneuver, :epoch_outside_scenario}}

      is_struct(burn, FiniteBurn) and stop > t ->
        {:ok, [{t, 2, {:start, burn}}, {stop, 0, {:stop, burn}}]}

      is_struct(burn, ImpulsiveBurn) ->
        if not is_struct(burn.axes, Frame) or Frame.compatible?(burn.axes, state.frame),
          do: {:ok, [{t, 1, {:impulse, burn}}]},
          else: {:error, {:unsupported_maneuver, :frame}}

      true ->
        {:error, {:invalid_scenario, :maneuvers}}
    end
  end

  defp boundary(actions, segment, reports, dry) do
    Enum.reduce_while(actions, {:ok, segment, reports}, fn action, {:ok, s, rows} ->
      case transition(action, s, rows) do
        {:ok, %{mass: m}, _} when m < dry or m <= 0 -> {:halt, {:error, :propellant_exhausted}}
        {:ok, _, _} = next -> {:cont, next}
        error -> {:halt, error}
      end
    end)
  end

  defp transition({:start, _}, %{burn: b}, _) when b != nil,
    do: {:error, :overlapping_finite_burns}

  defp transition({:start, b}, s, rows) do
    flow = b.thrust_n / (b.isp_s * @g0)

    row = %{
      id: b.id,
      type: :finite_burn,
      epoch: Epoch.to_map(b.epoch),
      duration_s: b.duration_s,
      thrust_n: b.thrust_n,
      isp_s: b.isp_s,
      direction: Tuple.to_list(b.direction),
      frame: b.axes,
      mass_before_kg: s.mass,
      propellant_used_kg: flow * b.duration_s,
      delta_v_magnitude_km_s: 0.0
    }

    dm = add_partial(s.dm, b.id, :start, flow)
    {:ok, %{s | burn: b, flow: flow, dm: dm}, Map.put(rows, b.id, row)}
  end

  defp transition({:stop, b}, s, rows) do
    dm = s.dm |> add_partial(b.id, :start, -s.flow) |> add_partial(b.id, :duration, -s.flow)

    {:ok, %{s | burn: nil, flow: 0.0, dm: dm},
     Map.update!(rows, b.id, &Map.put(&1, :mass_after_kg, s.mass))}
  end

  defp transition({:impulse, b}, s, rows) do
    dv = Vector3.norm(b.delta_v_km_s)
    ratio = if b.isp_s, do: :math.exp(-1000 * dv / (@g0 * b.isp_s)), else: 1.0
    mass = s.mass * ratio
    dm = Map.new(s.dm, fn {k, x} -> {k, ratio * x} end)
    dm = add_partial(dm, b.id, :epoch, s.flow * (1 - ratio))

    dm =
      if b.isp_s && dv > 0 do
        Enum.reduce(Enum.with_index([:dv_1, :dv_2, :dv_3]), dm, fn {name, i}, acc ->
          add_partial(
            acc,
            b.id,
            name,
            -mass * 1000 * elem(b.delta_v_km_s, i) / (b.isp_s * @g0 * dv)
          )
        end)
      else
        dm
      end

    row =
      Map.merge(ImpulsiveBurn.assumptions(b), %{
        delta_v_km_s: Tuple.to_list(b.delta_v_km_s),
        isp_s: b.isp_s,
        mass_before_kg: s.mass,
        mass_after_kg: mass,
        propellant_used_kg: s.mass - mass
      })

    {:ok, %{s | mass: mass, dm: dm}, Map.put(rows, b.id, row)}
  end

  defp add_partial(dm, id, name, value) do
    key = {:maneuver, id, name}

    case dm do
      %{^key => previous} -> %{dm | key => previous + value}
      _ -> dm
    end
  end

  def mass_partials(%{burn: nil, dm: dm}, _), do: dm

  def mass_partials(s, t),
    do: add_partial(s.dm, s.burn.id, :thrust, -(t - s.time) / (s.burn.isp_s * @g0))

  defp account(%{burn: nil}, _, _, rows), do: rows
  defp account(_, _, mass, rows) when mass <= 0, do: rows

  defp account(s, t, mass, rows) do
    dv = s.burn.isp_s * @g0 / 1000 * :math.log(1 + s.flow * (t - s.time) / mass)
    Map.update!(rows, s.burn.id, &Map.update!(&1, :delta_v_magnitude_km_s, fn x -> x + dv end))
  end

  @doc "Mass in kilograms at absolute seconds since J2000, after any impulses at that epoch."
  def mass_at(%{reference_epoch: origin} = plan, %Epoch{} = epoch),
    do: mass_at_elapsed(plan, Epoch.diff(epoch, origin))

  def mass_at(%{reference_epoch: origin} = plan, t),
    do: mass_at_elapsed(plan, t - Epoch.to_seconds(origin))

  def mass_at(s, t), do: s.mass - s.flow * (t - s.time)

  defp mass_at_elapsed(%{events: events, initial: initial}, t) do
    events
    |> Enum.take_while(fn {dt, _} -> dt <= t end)
    |> List.last()
    |> case do
      nil -> mass_at(initial, t)
      {_, event} -> mass_at(event.after, t)
    end
  end

  def prepare(s, parameters \\ [])

  def prepare(%{maneuvers: []}, parameters) do
    case Enum.find(parameters, &match?({:maneuver, _, _}, &1)) do
      nil -> {:ok, nil}
      {:maneuver, id, n} -> {:error, {:unsupported_maneuver_parameter, id, n}}
    end
  end

  def prepare(s, parameters) do
    with {:ok, plan} <- compile(s, parameters),
         :ok <- validate_parameters(s, plan, parameters),
         do: {:ok, plan}
  end

  defp validate_parameters(s, plan, parameters) do
    controls = for {:maneuver, _, _} = p <- parameters, do: p

    Enum.reduce_while(controls, :ok, fn {:maneuver, id, name}, _ ->
      burn = Enum.find(s.maneuvers, &(&1.id == id))

      valid =
        case burn do
          %ImpulsiveBurn{} -> name in [:epoch, :dv_1, :dv_2, :dv_3]
          %FiniteBurn{} -> name in [:start, :duration, :thrust, :dir_1, :dir_2, :dir_3]
          _ -> false
        end

      ambiguous =
        Enum.any?(plan.events, fn {_, e} ->
          length(e.actions) > 1 and
            Enum.any?(e.actions, fn {kind, b} ->
              b.id == id and
                ((kind == :impulse and name == :epoch) or (kind == :start and name == :start) or
                   (kind == :stop and name in [:start, :duration]))
            end)
        end)

      cond do
        not valid ->
          {:halt, {:error, {:unsupported_maneuver_parameter, id, name}}}

        ambiguous ->
          {:halt, {:error, :ambiguous_maneuver_timing}}

        is_struct(burn, ImpulsiveBurn) and burn.isp_s != nil and name != :epoch and
            Vector3.norm(burn.delta_v_km_s) == 0 ->
          {:halt, {:error, :undefined_mass_derivative}}

        true ->
          {:cont, :ok}
      end
    end)
  end

  def reject_maneuver_batch(scenarios) do
    if Enum.any?(scenarios, &(Map.get(&1, :maneuvers, []) != [])),
      do: {:error, {:unsupported_scenario, :maneuvers}},
      else: :ok
  end

  def maneuver_assumptions(nil),
    do: %{
      maneuver_model: :impulsive_burns,
      maneuver_count: 0,
      total_delta_v_km_s: 0,
      maneuvers: []
    }

  def maneuver_assumptions(plan) do
    %{
      maneuver_model:
        if(Enum.any?(plan.reports, &(&1.type == :finite_burn)),
          do: :scheduled_burns,
          else: :impulsive_burns
        ),
      maneuver_count: length(plan.reports),
      maneuvers: plan.reports,
      total_delta_v_km_s: Enum.sum_by(plan.reports, & &1.delta_v_magnitude_km_s)
    }
  end
end
