defmodule Orbital.ManeuverDesign.BudgetTransfer do
  @moduledoc false
  alias Orbital.{Components.Catalog, ManeuverDesign.Injection, Propulsion}

  def system do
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

  def problem(system) do
    {problem, opts} = Injection.input(:transfer)
    [burn] = problem.scenario.maneuvers

    engine =
      Map.take(system.modes["bol"], [
        :mode,
        :system_digest,
        :thrust_n,
        :isp_s,
        :mass_flow_kg_s,
        :axis_body
      ])

    scenario = %{
      problem.scenario
      | spacecraft: Propulsion.spacecraft(system),
        maneuvers: [%{burn | isp_s: engine.isp_s}]
    }

    {%{problem | scenario: scenario, engine: engine}, opts}
  end

  def entries(plan) do
    entry = %{"mode" => "bol", "phase" => "transfer", "category" => "injection"}
    prior = Map.merge(entry, %{"source" => "Prior allocation", "propellant_kg" => 10})
    injection = Map.put(entry, "plan", plan)
    {[injection], [prior, injection]}
  end

  defp example(name) do
    Application.app_dir(:orbital_components, "priv/examples/propulsion_spacecraft_#{name}.json")
    |> File.read!()
    |> JSON.decode!()
  end
end
