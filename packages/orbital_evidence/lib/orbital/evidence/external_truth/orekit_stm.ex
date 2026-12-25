defmodule Orbital.Evidence.ExternalTruth.OrekitSTM do
  @moduledoc "Offline comparison of Cartesian linear perturbations with the Orekit matrices harvester."
  alias Orbital.Astro.Environment.ExponentialAtmosphereProvider
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Evidence.ExternalTruth.OrekitJ2DragEnvelope, as: Envelope
  alias Orbital.Evidence.TrajectoryComparison, as: Comparison

  @model "integrator.variational"
  @columns ~w(x y z vx vy vz Cd)

  def source(cases, case_digest) do
    b = Orbital.Evidence.Truth.load!("truth.orekit.j2_drag_stm")
    reference = b.members["reference.csv"]

    refs =
      reference
      |> String.split("\n", trim: true)
      |> Enum.map(fn line ->
        [id, t | matrix] = String.split(line, ",")
        {id, {String.to_float(t), Enum.map(matrix, &String.to_float/1)}}
      end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    input = Orbital.Artifact.Dataset.Bundle.input_digest!(b, "case.properties")

    unless case_digest == input,
      do: raise(ArgumentError, "STM generator input mismatch: case.properties")

    summaries = Enum.flat_map(cases, &compare(&1, Map.fetch!(refs, &1["id"])))

    files =
      for m <- b.descriptor.members,
          m["role"] == "generator",
          into: %{},
          do: {m["name"], m["sha256"]}

    identity = Orbital.Artifact.Dataset.Bundle.reference(b)

    report =
      Comparison.report(
        identity,
        %{"name" => "Apache Orekit", "version" => "13.1.7", "source_files" => files},
        summaries
      )

    {"orekit.variational",
     %{
       "kind" => "trajectory",
       "dataset" => identity,
       "scope" =>
         "Linear responses to 1 m position, 1 mm/s velocity and 0.01 Cd perturbations across eight matched J2 and drag arcs.",
       "artifact" => report
     }, Map.new(summaries, &{&1["id"], [@model]})}
  end

  defp compare(config, reference) do
    {s, atmosphere} = Envelope.scenario_and_atmosphere(config)

    forces = [
      {Numerical.Gravity, [degree: 2]},
      {AtmosphericDrag, [atmosphere_provider: {ExponentialAtmosphereProvider, atmosphere}]}
    ]

    {:ok, result} =
      Numerical.propagate_variational(
        s,
        forces,
        {Numerical.RK4, [max_step_s: config["integrator_step_s"]]},
        parameters: [{:force, 1, :drag_coefficient}]
      )

    actual =
      Enum.zip_with(result.trajectory.states, result.stm, fn state, matrix ->
        {Orbital.Foundation.Epoch.to_seconds(state.epoch), matrix}
      end)

    coords = Comparison.coordinates("EME2000", "TDB", "2000-01-01T12:00:00")

    policy =
      Comparison.policy("Component bounds on the response to each declared perturbation.", %{
        "position_component" => 1.0e-8,
        "velocity_component" => 1.0e-11
      })

    for {name, column} <- Enum.with_index(@columns) do
      scale =
        cond do
          column < 3 -> 0.001
          column < 6 -> 0.000001
          true -> 0.01
        end

      rows = fn samples ->
        for {t, matrix} <- samples do
          {r, v} =
            matrix
            |> Enum.drop(column)
            |> Enum.take_every(7)
            |> Enum.map(&(&1 * scale * 1000))
            |> Enum.split(3)

          {t, r, v}
        end
      end

      run = %{"integrator" => "RK4", "column" => name, "perturbation_km_km_s_or_Cd" => scale}

      {:ok, summary} =
        Comparison.compare(
          config["id"] <> "." <> name,
          %{coordinates: coords, rows: rows.(reference)},
          %{coordinates: coords, rows: rows.(actual)},
          run,
          policy
        )

      summary
    end
  end
end
