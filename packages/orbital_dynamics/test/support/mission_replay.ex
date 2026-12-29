defmodule MissionReplay do
  @moduledoc false
  @behaviour Orbital.Optimization.LocalSearch.Feasibility
  alias Orbital.Campaign.Planner.HardFeasibility, as: Hard
  alias Orbital.CampaignEvidence.SourceEvidenceRegistry, as: Registry
  alias Orbital.Optimization.LocalSearch
  alias MissionReplay.{Geometry, Service}
  @root Path.expand("../../../../examples/mission_planning", __DIR__)
  @keys ~w(position_km velocity_km_s target_deg station_deg reference_look dwell_s inertia_kg_m2 bright cone_axis roll tx_pattern rx_pattern rate_deg_s accel_deg_s2 settle_s cone_deg half_fov_deg sensor_bps frequency_hz power_w clock_sps acquisition_s grant_s capacity_bit backlog_bit battery_wh initial_wh floor_soc mu_km3_s2 j2 radius_km inverse_flattening spin_rad_s horizon_s anchor_s rk4_s scan_s root_s guard_s wheel_nms motor_nm momentum_headroom torque_headroom line_loss_db temperature_k es_n0_db margin_db bandwidth_hz roll_off bits_per_symbol link_step_s link_tolerance_s polarization implementation_loss_db modulation_loss_db net_w mount_wxyz)a
  def cases, do: ~w(nominal battery recorder keepout contact)

  def deadlines,
    do: File.read!(Path.join(@root, "expected/deadline.txt")) |> String.split("\n", trim: true)

  def expected,
    do:
      File.read!(Path.join(@root, "expected/results.txt"))
      |> String.split("\n", trim: true)
      |> Enum.chunk_every(4)

  defp table(name) do
    rows = File.read!(Path.join([@root, "scenarios", name])) |> String.split("\n", trim: true)

    result =
      Map.new(rows, fn row ->
        [field | values] = String.split(row)
        key = String.to_existing_atom(field)
        true = key in @keys

        n =
          cond do
            key in [:net_w, :mount_wxyz] ->
              4

            key in ~w(position_km velocity_km_s target_deg station_deg reference_look dwell_s inertia_kg_m2 bright cone_axis roll tx_pattern rx_pattern)a ->
              3

            true ->
              1
          end

        ^n = length(values)

        v =
          Enum.map(values, fn x ->
            {f, ""} = Float.parse(x)
            f
          end)

        {key, if(n == 1, do: hd(v), else: List.to_tuple(v))}
      end)

    true = map_size(result) == length(rows)
    result
  end

  def inputs do
    base = table("nominal")
    true = map_size(base) == length(@keys)
    for name <- cases(), do: {name, Map.merge(base, table(name))}
  end

  def run({name, p}) do
    g = Geometry.prepare(p)
    radio = Service.prepare(p)
    rows = for i <- 0..2, do: Service.run(p, radio, g, i)
    # The local neighborhood is ordered seed, decrease, increase.
    score = fn %{"slot" => slot} ->
      %{science_bits: Enum.fetch!(rows, Map.fetch!(%{0 => 0, -1 => 1, 1 => 2}, slot)).score}
    end

    search =
      LocalSearch.explainable(%{slot: 0}, score,
        steps: %{slot: 1},
        id_prefix: "east",
        feasibility: {__MODULE__, {p, rows}}
      )

    checks = search["candidate_feasibility_evaluations"]
    selected = Enum.find_index(checks, &(&1["id"] == search["selected_id"]))
    winner = if selected, do: Enum.fetch!(rows, selected).id, else: "none"

    %{
      name: name,
      winner: winner,
      rows: rows,
      search: search,
      summary: Enum.zip_with(rows, checks, &summary/2)
    }
  end

  def prepare({p, rows}, alternatives) do
    {candidates, entries} =
      Enum.zip(alternatives, rows)
      |> Enum.reject(fn {_, r} -> Map.has_key?(r, :refusal) end)
      |> Enum.map(fn {a, r} ->
        id = a["id"]

        threshold = %{
          "operator" => "greater_than_or_equal",
          "metric" => "minimum_battery_state_of_charge",
          "threshold" => p.floor_soc
        }

        link = %{
          "operator" => "greater_than_or_equal",
          "metric" => "completion_fraction",
          "threshold" => 1.0,
          "required_volume_mb" => r.score / 8.0e6
        }

        candidate = %{
          "alternative_id" => id,
          "resource_state_trace" => r.trace,
          "resource_threshold" => threshold,
          "downlink_pass_capacity" => r.offer,
          "downlink_threshold" => link
        }

        {candidate,
         Registry.entry(id, "mission-r1", a["parameters"], r.trace["id"], r.offer["id"])}
      end)
      |> Enum.unzip()

    config =
      if candidates != [] do
        config = %{
          "mode" => "hard",
          "candidates" => candidates,
          "evidence_registry" => Registry.build(Map.new(entries))
        }

        Hard.prepare(config, alternatives)
      end

    {config, p, Map.new(Enum.zip_with(alternatives, rows, &{&1["id"], &2}))}
  end

  def evaluate(a, state), do: hd(evaluate_batch([a], state))

  def evaluate_batch(alternatives, {config, p, rows}) do
    complete =
      Enum.reject(alternatives, fn a -> Map.has_key?(Map.fetch!(rows, a["id"]), :refusal) end)

    checks =
      if complete == [],
        do: %{},
        else: Map.new(Hard.evaluate_batch(complete, config), &{&1["alternative_id"], &1})

    for a <- alternatives do
      id = a["id"]
      r = Map.fetch!(rows, id)

      if Map.has_key?(r, :refusal) do
        %{"id" => id, "eligible" => false, "refusal" => r.refusal}
      else
        combine(r, id, p, Map.fetch!(checks, id))
      end
    end
  end

  defp combine(r, id, p, h) do
    s = r.data["spacecraft"]["sc"]["sources"][r.id]

    reasons =
      Enum.map(h["blocker_reasons"], fn
        "resource_threshold_not_met" -> "battery"
        "downlink_threshold_not_met" -> "capacity"
      end)

    gates =
      for {true, reason} <- [
            {r.fov > p.half_fov_deg, "fov"},
            {s["overflow_bit"] > 0, "overflow"},
            {s["delivered_bit"] < r.score, "shortfall"}
          ],
          do: reason

    %{
      "id" => id,
      "eligible" => h["eligible"] and gates == [],
      "hard" => h,
      "reasons" => reasons ++ gates
    }
  end

  def mode, do: "mission"
  def assumptions(_), do: %{"requires_full_product" => true}
  def result_fields(_, _, _, _), do: %{}
  def model_limits(limits), do: ["sampled_staring_fov" | limits]

  defp route(plan),
    do: if(get_in(plan, ["keep_out", "status"]) == "detoured", do: "detour", else: "direct")

  defp summary(%{id: id, refusal: {leg, evidence}}, _) do
    [id, "refused", leg, evidence["reason"]] ++ List.wrap(evidence["required_s"])
  end

  defp summary(r, check) do
    {a, b} = r.target
    {c, d} = r.station
    sc = r.data["spacecraft"]["sc"]
    t = sc["totals"]
    s = sc["sources"][r.id]
    charge = hd(check["hard"]["threshold_evaluations"])
    limit = Enum.min_by(r.trace["trace_rows"], & &1["state_after"]["battery_state_of_charge"])
    status = if check["eligible"], do: "eligible", else: Enum.join(check["reasons"], "+")

    [
      r.id,
      status,
      route(r.first),
      route(r.second),
      a,
      b,
      r.on,
      r.off,
      c,
      d,
      r.stop,
      r.first["required_s"],
      r.second["required_s"],
      r.fov,
      charge["actual"] - charge["threshold"],
      limit["effect_at_s"],
      r.offer["observed_margin_db"]["minimum_db"],
      r.offer["supported_bits"],
      r.allocated["supported_bits"],
      t["delivered_bit"],
      t["backlog_bit"],
      sc["peak_bit"],
      s["generated_bit"],
      s["write_rejected_bit"],
      s["overflow_bit"],
      s["delivered_bit"],
      s["backlog_bit"],
      t["delivered_bit"] - s["delivered_bit"],
      t["backlog_bit"] - s["backlog_bit"],
      s["generated_bit"] - s["delivered_bit"]
    ]
  end
end
