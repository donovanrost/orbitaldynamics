defmodule Orbital.EstimationStudy.FilterWorker do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.Astro.{Scenario, Propagators.Numerical.Gravity}
  alias Orbital.Estimation.{Filter, Native}
  alias Orbital.EstimationStudy
  alias Orbital.EstimationStudy.Inputs
  alias Orbital.Foundation.{Spacecraft, StateVector}

  def identity do
    modules =
      for mod <- [
            EstimationStudy,
            Orbital.Estimation,
            Orbital.Estimation.Problem,
            Orbital.Estimation.Linearization,
            Orbital.Estimation.Fit,
            Orbital.Estimation.Result,
            Filter,
            Filter.Observation,
            Filter.Algebra,
            Orbital.Estimation.GNSS,
            Orbital.Estimation.Station,
            Orbital.Estimation.Station.Native,
            Native
          ],
          do: mod.module_info(:md5)

    library =
      :orbital_estimation |> :code.priv_dir() |> Path.join("estimation.so") |> File.read!()

    {modules, :crypto.hash(:sha256, library)}
  end

  def run({method, source, base}, dir, hold) do
    File.mkdir_p!(dir)
    key = Encoding.content_digest(source)

    {:ok, summary} =
      EstimationStudy.run(source, base,
        manifest_sha256: key,
        output: Path.join(dir, "solution.json")
      )

    files = Map.new(summary["outputs"], &{Path.basename(&1), File.read!(&1)})
    result = {key, summary["solution_digest"], files, direct(method, source, base)}

    if hold do
      Process.register(self(), :filter_result)

      receive do
        :deliver -> :ok
      end
    end

    result
  end

  defp direct(:measurements, source, base) do
    {:ok, rows, _} = Inputs.load(source["measurements"], base)
    Enum.map(rows, & &1.id)
  end

  defp direct(method, source, base) do
    {:ok, rows, _} = Inputs.load(source["measurements"], base)
    state = source["state"]
    {:ok, epoch} = Inputs.epoch(state["epoch"])
    {:ok, frame} = Inputs.frame(state["frame"])
    [x, y, z, vx, vy, vz] = state["value"]
    st = StateVector.new!({x, y, z}, {vx, vy, vz}, epoch, frame)
    name = source["object_name"]
    duration = source["duration_s"]

    s =
      Scenario.new!(name, Spacecraft.new!(name, 1), st,
        duration_s: duration,
        output_step_s: duration
      )

    outputs =
      Enum.map(source["reporting_epochs"], fn t ->
        {:ok, e} = Inputs.epoch(t)
        e
      end)

    {:ok, r} =
      if method == :batch do
        Orbital.Estimation.estimate(s, [{Gravity, [degree: 0]}], rows,
          frame_policy: Orbital.Astro.EarthOrientation.Timeline.nominal(),
          output_epochs: outputs
        )
      else
        Filter.run(s, [{Gravity, [degree: 0]}], rows,
          method: method,
          smoother: true,
          covariance: source["estimator"]["covariance"],
          output_epochs: outputs
        )
      end

    r
  end
end
