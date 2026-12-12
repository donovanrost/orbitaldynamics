defmodule Orbital.ManeuverDesign.Plan do
  @moduledoc "Serializable targeting evidence and adapters for replay and OPM impulse blocks."
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Foundation.Maneuver.{FiniteBurn, ImpulsiveBurn}
  alias Orbital.Ccsds.Opm

  def build(problem, ev, history) do
    forces =
      Enum.zip_with(problem.forces, ev.forces, fn {module, _}, description ->
        {module, description}
      end)

    digest =
      :crypto.hash(
        :sha256,
        :erlang.term_to_binary(%{problem | forces: forces}, [:deterministic])
      )
      |> Base.encode16(case: :lower)

    goals =
      Enum.zip_with(problem.goals, ev.rows, fn g, row ->
        Map.merge(g, %{achieved: row.value, residual: row.residual})
      end)

    total_dv = Enum.sum_by(ev.reports, & &1.delta_v_magnitude_km_s)

    json(%{
      schema_contract: "maneuver_design_plan.v1",
      problem_fingerprint: digest,
      seed: problem.seed,
      provenance: %{
        scenario_id: problem.scenario.id,
        forces: ev.forces,
        integrator: %{module: elem(problem.integrator, 0), options: elem(problem.integrator, 1)},
        mu_km3_s2: problem.mu
      },
      status: "converged",
      goals: goals,
      controls: problem.controls,
      burns: ev.reports,
      history: history,
      total_delta_v_km_s: total_dv,
      propellant_used_kg: Enum.sum_by(ev.reports, & &1.propellant_used_kg)
    })
    |> then(fn plan ->
      if problem.engine, do: Map.put(plan, "engine", json(problem.engine)), else: plan
    end)
    |> reference_cost(problem.impulsive_seed_delta_v_km_s, ev.reports, problem.controls)
  end

  defp reference_cost(plan, nil, _, _), do: plan

  defp reference_cost(plan, reference, reports, controls) do
    ids = MapSet.new(controls, & &1.burn_id)

    cost =
      reports
      |> Enum.filter(&MapSet.member?(ids, &1.id))
      |> Enum.sum_by(& &1.delta_v_magnitude_km_s)

    Map.merge(plan, %{
      "impulsive_seed_delta_v_km_s" => reference,
      "delta_v_above_seed_km_s" => cost - reference
    })
  end

  defp json(nil), do: nil
  defp json(true), do: true
  defp json(false), do: false
  defp json(atom) when is_atom(atom), do: Atom.to_string(atom)
  defp json(%_{} = s), do: json(Map.from_struct(s))
  defp json(map) when is_map(map), do: Map.new(map, fn {k, v} -> {to_string(k), json(v)} end)
  defp json(t) when is_tuple(t), do: json(Tuple.to_list(t))
  defp json(l) when is_list(l), do: Enum.map(l, &json/1)
  defp json(v), do: v

  @doc "Reconstructs scheduled burns from a JSON-decoded plan in its original inertial frame."
  def replay(%{"burns" => rows}, %Frame{} = frame) do
    Enum.reduce_while(rows, {:ok, []}, fn row, {:ok, acc} ->
      case burn(row, frame) do
        {:ok, b} -> {:cont, {:ok, [b | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, rev} -> {:ok, Enum.reverse(rev)}
      error -> error
    end
  rescue
    _ in [ArgumentError, FunctionClauseError, KeyError] -> {:error, :invalid_burn_record}
  end

  defp burn(r, frame) do
    axes =
      Enum.find([:inertial, :rtn, :ric, :tnw, :vnc, :lvlh], &(to_string(&1) == r["frame"])) ||
        if(to_string(frame.name) == r["frame"], do: frame)

    with true <- axes != nil,
         {:ok, scale} <- Epoch.parse_scale(r["epoch_scale"]) do
      epoch = Epoch.new!(r["epoch_s"], scale)

      case r["type"] do
        "impulsive_burn" ->
          {:ok,
           ImpulsiveBurn.new!(r["id"], epoch, List.to_tuple(r["delta_v_km_s"]), axes,
             isp_s: r["isp_s"]
           )}

        "finite_burn" ->
          {:ok,
           FiniteBurn.new!(
             r["id"],
             epoch,
             r["duration_s"],
             r["thrust_n"],
             r["isp_s"],
             List.to_tuple(r["direction"]),
             axes
           )}

        _ ->
          {:error, :invalid_burn_record}
      end
    else
      _ -> {:error, :invalid_burn_record}
    end
  end

  def opm_blocks(%{burns: burns, plan: plan}, metadata) do
    Enum.zip(burns, plan["burns"])
    |> Enum.reduce_while({:ok, []}, fn
      {%FiniteBurn{}, _}, _ ->
        {:halt, {:error, :finite_opm_unsupported}}

      {b, r}, {:ok, acc} ->
        case Opm.from_burn(b, metadata,
               pre_burn_mass_kg: r["mass_before_kg"],
               delta_mass_kg: -r["propellant_used_kg"]
             ) do
          {:ok, block} -> {:cont, {:ok, [block | acc]}}
          error -> {:halt, error}
        end
    end)
    |> case do
      {:ok, rev} -> {:ok, Enum.reverse(rev)}
      error -> error
    end
  end
end
