defmodule DeploymentCases do
  def input(strategy, phases, h \\ 450) do
    low = %{"area_m2" => 0.03, "drag_coefficient" => 2.2}
    high = %{"area_m2" => 0.3, "drag_coefficient" => 2.2}

    craft =
      for i <- 1..length(phases) do
        v = %{"id" => "sat-#{i}", "mass_kg" => 5, "low" => low}

        if strategy == "drag",
          do: Map.put(v, "high", high),
          else: Map.merge(v, %{"isp_s" => 220, "capacity_m_s" => 150})
      end

    shell = %{
      "id" => "leo",
      "type" => "planes",
      "altitude_km" => h,
      "inclination_deg" => 53,
      "planes" => [%{"raan_deg" => 0, "phases_deg" => phases}]
    }

    input = %{
      "design" => %{"shells" => [shell]},
      "epoch_s" => 631_108_800,
      "strategy" => strategy,
      "craft" => craft,
      "release" => %{"altitude_km" => h, "phase_deg" => 0, "raan_deg" => 0},
      "deadlines_s" => [10 * 86400]
    }

    if strategy == "drag",
      do: input,
      else: Map.put(input, "drift_altitudes_km", [h - 10, h - 1, h + 1, h + 10])
  end

  def sensitivity do
    input("drag", [0, 2, 4, 6])
    |> Map.merge(%{
      "refine_s" => 0,
      "actual_bands" => ["low", "high"],
      "replan_epochs_s" => [216_000, 518_400]
    })
  end
end
