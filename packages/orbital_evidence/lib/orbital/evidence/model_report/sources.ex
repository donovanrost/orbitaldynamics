defmodule Orbital.Evidence.ModelReport.Sources do
  @moduledoc "The offline sources and case-to-model associations used by the workspace report."
  alias Orbital.Evidence.ExternalTruth.{ItrfMissionBaseline, OrekitJ2DragEnvelope, OrekitLeoCase}
  alias Orbital.Evidence.ModelReport

  @cio "environment.earth_rotation.cio"
  @teme "environment.earth_rotation.teme"
  @station "geometry.wgs84_station"
  @mission %{
    "propagation" => ["propagator.j2"],
    "frame_only" => [@cio <> ".reference_samples"],
    "end_to_end" => ["propagator.j2", @cio],
    "station" => ["propagator.j2", @cio, @station]
  }

  def generate(records, rollup) do
    vallado = Orbital.Evidence.StandardSuite.load!("vallado")

    with {:ok, sgp4} <- Orbital.Evidence.ExternalTruth.Sgp4Vectors.compare(vallado),
         {:ok, comparison, cases, case_digest} <- OrekitJ2DragEnvelope.comparison_with_inputs(),
         {:ok, envelope} <- result(comparison),
         {:ok, adaptive_result, mission_result, eop_ref, checks} <-
           ItrfMissionBaseline.comparisons(),
         {:ok, adaptive} <- result(adaptive_result),
         {:ok, mission} <- result(mission_result),
         {:ok, native} <- result(OrekitLeoCase.verify()),
         {:ok, leo} <- ModelReport.FixtureSummary.from_native(native) do
      registration = OrekitLeoCase.registration()

      orientation = [%{"role" => "earth_orientation", "ref" => eop_ref}]

      inputs = %{
        "propagation" => [],
        "frame_only" => orientation,
        "end_to_end" => orientation,
        "station" => orientation
      }

      external = [
        Orbital.Evidence.ExternalTruth.OrekitSTM.source(cases, case_digest),
        {"vallado.sgp4",
         source(
           "trajectory",
           "Published TEME states and PyERFA frame rotations. Error offsets and the epoch error for catalog 33334 are checked separately in SGP4 behaviour tests.",
           sgp4
         ),
         Map.new(sgp4["cases"], fn c ->
           models =
             case String.split(c["id"], ".", parts: 2) do
               ["teme", _] -> ["propagator.sgp4"]
               ["itrf", _] -> ["propagator.sgp4", @teme]
               ["gcrf", _] -> ["propagator.sgp4", @teme, @cio]
             end

           {c["id"], models}
         end)},
        {"orekit.j2_drag_envelope",
         source("trajectory", OrekitJ2DragEnvelope.registration()["covered_regime"], envelope),
         Map.new(envelope["cases"], &{&1["id"], ["propagator.j2_drag.orekit_envelope"]})},
        {"orekit.dop853",
         source(
           "trajectory",
           "Cartesian adaptive integration over two hours of Earth J2 gravity.",
           adaptive
         )
         |> Map.merge(%{
           "case_inputs" => %{"adaptive_j2" => []},
           "reference_data_checks" => %{"findings" => []}
         }), %{"adaptive_j2" => ["integrator.dop853"]}},
        {"orekit.itrf_mission",
         source(
           "trajectory",
           "Two-hour EME2000, observed EOP and WGS-84 mission baseline.",
           mission
         )
         |> Map.merge(%{"case_inputs" => inputs, "reference_data_checks" => checks}), @mission},
        {registration["id"],
         Map.merge(source("external_fixture", registration["covered_regime"], leo), %{
           "reference_tool" => %{"name" => "Orekit", "version" => "13.1.7"},
           "tolerances" => registration["tolerances"]
         }),
         %{
           leo["fixture_id"] =>
             ~w(propagator.j2_drag event.access_windows.bracketed_bisection event.eclipses)
         }}
      ]

      curated =
        for row <- Map.fetch!(rollup, "reports"),
            !String.starts_with?(row["model_id"], "artifact.") do
          id = row["fixture_id"]
          {:ok, fixture} = Orbital.Evidence.reference_fixture(id)

          {id,
           Map.put(
             source("curated", fixture["reference_case"], row),
             "inputs",
             fixture["inputs"]
           ), %{id => [row["model_id"]]}}
        end

      entries =
        ModelReport.AstronomySuites.sources() ++
          ModelReport.Geodetic.sources() ++
          ModelReport.CaraProbability.sources() ++ external ++ curated

      ModelReport.build(
        records,
        Map.new(entries, fn {id, s, _} -> {id, s} end),
        Map.new(entries, fn {id, _, a} -> {id, a} end)
      )
    end
  end

  defp source(kind, scope, artifact),
    do:
      Map.merge(
        %{"kind" => kind, "scope" => scope, "artifact" => artifact},
        Map.take(artifact, ["dataset"])
      )

  defp result({:error, %{"status" => "fail", "schema_contract" => _} = artifact}),
    do: {:ok, artifact}

  defp result(other), do: other
end
