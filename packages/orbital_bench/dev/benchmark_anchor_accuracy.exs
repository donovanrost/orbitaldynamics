defmodule AnchorAccuracy do
  @moduledoc false
  alias Orbital.Events.EventSearch.Source
  alias Orbital.Foundation.{CentralBody, Vector3}
  alias Orbital.MissionReference.{BaselineCheck, AnchorSampler, ReferenceMission, TrajectoryBlocks}

  def run(args) do
    {:ok, %{"status" => "pass", "baseline_configuration" => config}} = BaselineCheck.verify()
    bundle = BaselineCheck.bundle_path()

    TrajectoryBlocks.with_store(fn scratch ->
      {path, horizon} =
        case args do
          [] -> {Path.join(bundle, "reference-output.csv"), 6_000}
          ["--day"] -> {generate_day!(bundle, scratch), 86_400}
          _ -> raise ArgumentError, "expected no arguments or --day"
        end

      [_header | lines] = path |> File.read!() |> String.split("\n", trim: true)

      reference =
        Enum.map(lines, fn line ->
          [t, x, y, z, vx, vy, vz] =
            line |> String.split(",") |> Enum.take(7) |> Enum.map(&String.to_float/1)

          {t, {x, y, z}, {vx, vy, vz}}
        end)

      true = elem(hd(reference), 0) == 0 and elem(List.last(reference), 0) == horizon

      trials =
        for spacing <- [1, 10, 30, 60],
            step <- Enum.uniq([1, spacing]) do
          trial(config, horizon, spacing, step, reference, scratch)
        end

      IO.puts(
        :json.encode(%{
          horizon_s: horizon,
          query_count: length(reference),
          reference_sha256: Base.encode16(:crypto.hash(:sha256, File.read!(path)), case: :lower),
          measurements: trials
        })
      )
    end)
  end

  defp generate_day!(bundle, scratch) do
    # MissionBaseline uses the first environment column as propagation time.
    # Geometry columns in its output are intentionally excluded from the comparison.
    for file <- ~w(case.properties MissionBaseline.java dependencies.lock generate.sh) do
      File.cp!(Path.join(bundle, file), Path.join(scratch, file))
    end

    epochs =
      for(minute <- 0..1439, offset <- [0, 9.5, 15, 29.5, 30, 45, 59.5], do: minute * 60 + offset) ++
        [86_400]

    File.write!(
      Path.join(scratch, "environment.csv"),
      ["elapsed_s,earth_angle_rad,sun_x,sun_y,sun_z\n" | Enum.map(epochs, &"#{&1},0,1,0,0\n")]
    )

    path = Path.join(scratch, "day.csv")

    {_, 0} =
      System.cmd("bash", [Path.join(scratch, "generate.sh"), path],
        stderr_to_stdout: true,
        into: IO.stream(:stderr, :line)
      )

    path
  end

  defp trial(config, horizon, spacing, step, reference, directory) do
    config = %{config | "duration_s" => horizon, "sample_step_s" => spacing, "max_step_s" => step}
    p = ReferenceMission.prepare_anchors!(config, directory)
    [asset] = p.assets
    {sample, _} = AnchorSampler.projectable!(p.assets, CentralBody.earth(), spacing, p.anchor_tables)

    errors =
      residuals(reference, spacing, fn elapsed -> sample.(asset, config["epoch_s"] + elapsed) end)

    hermite =
      if spacing >= 10 do
        states = TrajectoryBlocks.states(p.anchor_tables[asset.id]) |> Enum.to_list()

        source =
          Source.from_trajectory!(%{asset.trajectory | states: states},
            interpolation: :cubic_hermite
          )

        residuals(reference, spacing, fn elapsed ->
          Source.at(source, config["epoch_s"] + elapsed)
        end)
        |> Enum.reject(& &1.on_grid)
        |> summarize()
      else
        :null
      end

    {on_grid, off_grid} = Enum.split_with(errors, & &1.on_grid)

    %{
      anchor_spacing_s: spacing,
      mesh_rk4_max_step_s: step,
      anchors: p.anchor_tables[asset.id].size,
      cubic_hermite_off_grid: hermite,
      all: summarize(errors),
      on_grid: summarize(on_grid),
      off_grid: summarize(off_grid)
    }
  end

  defp residuals(reference, spacing, sample) do
    for {elapsed, position, velocity} <- reference do
      {:ok, state} = sample.(elapsed)

      %{
        on_grid: elapsed == spacing * trunc(elapsed / spacing),
        position_m: error(state.position_km, position),
        velocity_m_s: error(state.velocity_km_s, velocity)
      }
    end
  end

  defp error(km, reference),
    do: km |> Vector3.scale(1000) |> Vector3.subtract(reference) |> Vector3.norm()

  defp summarize([]), do: :null

  defp summarize(errors) do
    %{
      queries: length(errors),
      max_position_m: Enum.max_by(errors, & &1.position_m).position_m,
      max_velocity_m_s: Enum.max_by(errors, & &1.velocity_m_s).velocity_m_s
    }
  end
end

AnchorAccuracy.run(System.argv())
