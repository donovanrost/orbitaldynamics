# Compare exact reference members with an axial rotation and a circular-orbit
# phase shift. These sampled residuals are not exclusion certificates.
alias Orbital.Foundation.{CentralBody, Vector3}

alias Orbital.MissionReference.{
  ConstellationScaling,
  J2Sampler,
  ReferenceMission,
  TrajectoryBlocks
}

{mission, _} = ConstellationScaling.distinct_inputs!(720, 1)

members =
  for plane <- 0..1,
      phase <- [0, 1],
      do:
        Enum.find(
          Enum.slice(mission["assets"], plane * 360, 360),
          &(&1["initial_argument_of_latitude_deg"] == phase)
        )

mission =
  Map.merge(mission, %{
    "assets" => members,
    "duration_s" => 86400,
    "sample_step_s" => 30,
    "max_step_s" => 1
  })

TrajectoryBlocks.with_store(fn dir ->
  p = ReferenceMission.prepare_anchors!(mission, dir)
  body = CentralBody.earth()
  {sample, _} = J2Sampler.projectable!(p.assets, body, 30, p.anchor_tables)
  [ref | _] = p.assets
  base = hd(members)

  period =
    2 * :math.pi() *
      :math.sqrt(:math.pow(body.equatorial_radius_km + base["altitude_km"], 3) / body.mu_km3_s2)

  estimates = Map.new(p.metadata["orbit_estimates"], &{&1["asset_id"], &1["raan_deg"]})

  results =
    for {asset, spec} <- Enum.zip(p.assets, members) do
      phase = spec["initial_argument_of_latitude_deg"]
      tau = period * phase / 360
      delta = (estimates[asset.id] - estimates[ref.id]) * :math.pi() / 180

      errors =
        for dt <- 0..trunc(86400 - tau)//60 do
          t = mission["epoch_s"] + dt
          {:ok, predicted} = sample.(ref, t + tau)
          {:ok, actual} = sample.(asset, t)
          {x, y, z} = predicted.position_km

          rotated =
            {:math.cos(delta) * x - :math.sin(delta) * y,
             :math.sin(delta) * x + :math.cos(delta) * y, z}

          1000 * Vector3.norm(Vector3.subtract(rotated, actual.position_km))
        end

      %{
        asset: asset.id,
        phase_deg: phase,
        shift_s: tau,
        raan_delta_deg: estimates[asset.id] - estimates[ref.id],
        initial_error_m: hd(errors),
        max_sampled_error_m: Enum.max(errors),
        epochs: length(errors)
      }
    end

  IO.puts(:json.encode(results))
end)
