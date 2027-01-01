defmodule NavigationManeuver do
  @moduledoc false
  alias Orbital.{Components.Catalog, ManeuverDesign, Propulsion}
  alias Orbital.Artifact.Encoding
  alias Orbital.Astro.Scenario
  alias Orbital.Astro.Propagators.Numerical.{DOP853, Gravity}
  alias Orbital.Foundation.{Epoch, Frame, Maneuver.ImpulsiveBurn, StateVector}
  alias ManeuverDesign.{Budget, Control, Problem}

  @root Path.expand("../../../../examples/navigation_replay_consumer/src", __DIR__)

  def inputs do
    %{events: events} = Enum.find(NavigationReplay.inputs(@root), &(&1.name == "expiry"))
    system = system()

    for {name, n} <- [
          {"fresh", 2},
          {"exhausted", 2},
          {"boundary", 7},
          {"restart", 13},
          {"expired", 8},
          {"skipped", 2},
          {"early", 2},
          {"uninitialized", 0},
          {"no-solution", 2},
          {"duty", 2}
        ] do
      prefix = Enum.take(events, n)
      sample = if prefix == [], do: 0, else: elem(List.last(prefix), 1)

      now =
        case name do
          "early" -> sample - 1
          "skipped" -> sample + 300_000_000_001
          _ -> sample
        end

      %{
        name: name,
        events: prefix,
        system: system,
        now: now,
        target: if(name == "no-solution", do: 7100.0, else: 6800.0),
        prior: if(name == "exhausted", do: 69.99, else: 1.0),
        window: if(name == "duty", do: 1)
      }
    end
  end

  # Assemble the catalog-bound simulated transfer vehicle at the caller.
  defp system do
    design =
      example("design")
      |> put_in(["mass", "allowances", Access.at(0), "value"], 15)
      |> put_in(["mass", "allowances", Access.at(0), "source", "basis"], "Simulated transfer bus")

    reserve = %{
      "name" => "residual",
      "basis" => "kg",
      "value" => 1,
      "source" => "Simulated transfer"
    }

    conditions =
      example("conditions")
      |> put_in(["initial_state", "loaded_kg", "value"], 71)
      |> put_in(["initial_state", "loaded_kg", "source", "basis"], "Simulated transfer load")
      |> put_in(["policy", "reserves", "value"], [reserve])

    {:ok, compiled} = Propulsion.compile(design, Catalog.load!())
    {:ok, %{system: system}} = Propulsion.instantiate(compiled, conditions)
    system
  end

  defp example(name) do
    Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_#{name}.json")
    |> File.read!()
    |> JSON.decode!()
  end

  def run(job) do
    %{rows: rows} = NavigationReplay.run(job)

    estimate =
      case List.last(rows) do
        nil ->
          nil

        %{estimate: e} ->
          Map.merge(e, %{source: :recorded_estimate, expiry: e.last + 300_000_000_000})
      end

    gate = admit(estimate, job.now)

    result =
      if gate == "valid", do: solve(job, estimate), else: %{attempts: [], plan: nil, report: nil}

    evidence =
      Map.merge(result, %{
        name: job.name,
        input: digest(job),
        rows: rows,
        estimate: estimate,
        gate: gate
      })

    Map.put(evidence, :digest, digest(evidence))
  end

  def digest(term), do: :crypto.hash(:sha256, :erlang.term_to_binary(term, [:deterministic]))

  defp admit(nil, _), do: "missing"
  defp admit(%{valid: false}, _), do: "invalid"
  defp admit(%{t: t}, now) when now < t, do: "early"
  defp admit(%{expiry: expiry}, now) when now > expiry, do: "stale"
  defp admit(%{source: :recorded_estimate, valid: true}, _), do: "valid"

  def epoch(ns) do
    0 = rem(ns, 1_000_000_000)
    Epoch.new!(div(ns, 1_000_000_000), :gps) |> Epoch.convert!(:tdb)
  end

  defp solve(job, e) do
    time = epoch(e.t)
    {r, v} = Enum.split(e.x, 3)

    state =
      StateVector.new!(List.to_tuple(r), List.to_tuple(v), time, Frame.earth_inertial_j2000())

    engine =
      Map.take(job.system.modes["bol"], [
        :mode,
        :system_digest,
        :thrust_n,
        :isp_s,
        :mass_flow_kg_s,
        :axis_body
      ])

    burn = ImpulsiveBurn.new!("raise", time, {0.0, 0.01, 0.0}, :rtn, isp_s: engine.isp_s)

    scenario =
      Scenario.new!(:recorded_estimate, Propulsion.spacecraft(job.system), state,
        duration_s: 900,
        output_step_s: 60,
        maneuvers: [burn]
      )

    problem =
      Problem.new(
        scenario,
        [{Gravity, degree: 2}],
        {DOP853,
         [rel: 1.0e-13, abs_position_km: 1.0e-11, abs_velocity_km_s: 1.0e-14, max_step_s: 30]}
      )

    control = %Control{
      burn_id: burn.id,
      parameter: :dv_2,
      lower: 0.0,
      upper: 0.1,
      scale: 1.0,
      max_step: 0.02
    }

    goal = %{at: 900, quantity: :radius, target: job.target, tolerance: 1.0e-5}
    {result, attempts} = observed(%{problem | controls: [control], goals: [goal], engine: engine})

    case result do
      {:error, %{reason: reason, history: history}} ->
        %{status: reason, attempts: attempts, history: history, plan: nil, report: nil}

      {:ok, %{plan: plan, history: history, metrics: metrics}} ->
        sha = Encoding.content_digest(plan)
        {:ok, report} = Budget.evaluate(job.system, entries(job, plan, sha))

        %{
          status: :converged,
          attempts: attempts,
          evaluations: metrics.evaluations,
          history: history,
          plan: plan,
          plan_digest: sha,
          report: report,
          report_digest: Encoding.content_digest(report)
        }
    end
  end

  def entries(job, plan, sha) do
    fields = %{"mode" => "bol", "category" => "correction", "phase" => "simulation"}
    prior = Map.merge(fields, %{"source" => "Earlier allocation", "propellant_kg" => job.prior})
    burn = Map.merge(fields, %{"plan" => plan, "plan_sha256" => sha})
    [prior, if(job.window, do: Map.put(burn, "window_s", job.window), else: burn)]
  end

  # Failures lack evaluation metrics. Trace this solve task only, including failed trials.
  defp observed(problem) do
    session = :trace.session_create(:correction, self(), [])

    try do
      1 = :trace.function(session, {Problem, :evaluate, 2}, true, [:local])

      task =
        Task.async(fn ->
          receive do
            :start -> ManeuverDesign.solve(problem)
          end
        end)

      1 = :trace.process(session, task.pid, true, [:call])
      send(task.pid, :start)
      result = Task.await(task, 10_000)
      {result, collect(:trace.delivered(session, :all), [])}
    after
      :trace.session_destroy(session)
    end
  end

  defp collect(ref, xs) do
    receive do
      {:trace, _, :call, {Problem, :evaluate, [_, x]}} -> collect(ref, [x | xs])
      {:trace_delivered, :all, ^ref} -> Enum.reverse(xs)
    after
      5000 -> raise "missing trace barrier"
    end
  end
end
