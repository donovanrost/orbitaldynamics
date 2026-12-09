defmodule Orbital.Evidence.ModelReport.Sources do
  @moduledoc "The offline sources and case-to-model associations used by the workspace report."
  alias Orbital.Evidence.ExternalTruth.{ItrfMissionBaseline, OrekitJ2DragEnvelope, OrekitLeoCase}
  alias Orbital.Evidence.ModelReport

  @cio "environment.earth_rotation.cio"
  @station "geometry.wgs84_station"
  @mission %{
    "propagation" => ["propagator.j2"],
    "frame_only" => [@cio],
    "end_to_end" => ["propagator.j2", @cio],
    "station" => ["propagator.j2", @cio, @station]
  }

  def generate(records, rollup) do
    with {:ok, sgp4} <- Orbital.Evidence.ExternalTruth.Sgp4Vectors.compare(),
         {:ok, envelope} <- result(OrekitJ2DragEnvelope.trajectory_comparison()),
         {:ok, mission} <- result(ItrfMissionBaseline.verify()),
         {:ok, native} <- result(OrekitLeoCase.verify()),
         {:ok, leo} <- ModelReport.FixtureSummary.from_native(native) do
      registration = OrekitLeoCase.registration()

      external = [
        Orbital.Evidence.ExternalTruth.CaraProbability.source(),
        {"vallado.sgp4",
         source("trajectory", "Published TEME vectors and PyERFA frame rotations.", sgp4),
         Map.new(sgp4["cases"], fn c ->
           models =
             if String.starts_with?(c["id"], "teme."),
               do: ["propagator.sgp4"],
               else: ["propagator.sgp4", @cio]

           {c["id"], models}
         end)},
        {"orekit.j2_drag_envelope",
         source("trajectory", OrekitJ2DragEnvelope.registration()["covered_regime"], envelope),
         Map.new(envelope["cases"], &{&1["id"], ["propagator.j2_drag"]})},
        {"orekit.itrf_mission",
         source(
           "trajectory",
           "Two-hour EME2000, observed EOP and WGS-84 mission baseline.",
           mission
         ), @mission},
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

      entries = external ++ curated

      ModelReport.build(
        records,
        Map.new(entries, fn {id, s, _} -> {id, s} end),
        Map.new(entries, fn {id, _, a} -> {id, a} end)
      )
    end
  end

  defp source(kind, scope, artifact),
    do: %{"kind" => kind, "scope" => scope, "artifact" => artifact}

  defp result({:error, %{"status" => "fail", "schema_contract" => _} = artifact}),
    do: {:ok, artifact}

  defp result(other), do: other
end
