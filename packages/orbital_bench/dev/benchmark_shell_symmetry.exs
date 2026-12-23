# Independently propagate the seed and a member for one day under the same J2 dynamics.
alias Orbital.Astro.{Constellation, Propagators.J2}
alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, Vector3}
alias Orbital.MissionReference.ReferenceMission
body = CentralBody.earth()
epoch = Epoch.new!(0, :utc)
frame = Frame.earth_inertial_j2000()
year = 31_556_925.216

for name <- ["illumination", "mixed"] do
  design =
    ReferenceMission.load!(
      Application.app_dir(:orbital_mission_reference, "priv/constellations/#{name}.json")
    )

  {us, expansion} =
    :timer.tc(fn -> Constellation.expand!(design, [1, 0, 0], year) end)

  IO.inspect({name, :expansion_ms, us / 1000})

  bands =
    for shell <- design["shells"] do
      # A separate single-plane design fixes the phase offset at 45 degrees on each shell.
      test_shell =
        case shell["type"] do
          "planes" -> %{shell | "planes" => [%{"count" => 8, "phase_deg" => 0, "ltan_h" => 12}]}
          _ -> %{shell | "planes" => 1, "total" => 8, "phasing" => 0}
        end

      e = Constellation.expand!(%{"shells" => [test_shell]}, [1, 0, 0], year)
      {states, _} = Constellation.states(e, e.slots)
      members = Enum.zip_with(e.slots, states, &Map.put(&1, "initial_state", &2))
      [base, shifted | _] = Enum.sort_by(members, & &1["slot"])

      state = fn member ->
        cart = member["initial_state"]

        StateVector.new!(
          List.to_tuple(cart["position_km"]),
          List.to_tuple(cart["velocity_km_s"]),
          epoch,
          frame
        )
      end

      seed = state.(base)
      member = state.(shifted)
      index = Enum.find(expansion.slots, &(&1["shell"] == shell["id"]))["class"]
      cal = Enum.at(expansion.evidence["classes"], index)["calibration"]
      period = cal["period_s"]
      tau = period / 8
      angle = -cal["node_rate_deg_s"] * tau * :math.pi() / 180

      rotate = fn {x, y, z} ->
        {x * :math.cos(angle) - y * :math.sin(angle), x * :math.sin(angle) + y * :math.cos(angle),
         z}
      end

      {:ok, reference} = J2.coast(seed, body, tau, 10)

      {_, _, errors, radii} =
        Enum.reduce(0..1440, {reference, member, [], []}, fn minute,
                                                             {ref, actual, errors, radii} ->
          {ref, actual} =
            if minute == 0 do
              {ref, actual}
            else
              {:ok, r} = J2.coast(ref, body, 60, 10)
              {:ok, a} = J2.coast(actual, body, 60, 10)
              {r, a}
            end

          err = Vector3.norm(Vector3.subtract(rotate.(ref.position_km), actual.position_km))

          {ref, actual, [1000 * err | errors],
           [Vector3.norm(actual.position_km) - body.equatorial_radius_km | radii]}
        end)

      phase = fn s ->
        r = s.position_km
        {x, y, _} = h = Vector3.cross(r, s.velocity_km_s)
        n = {-y, x, 0}

        :math.atan2(Vector3.dot(Vector3.cross(n, r), h) / Vector3.norm(h), Vector3.dot(n, r)) *
          180 /
          :math.pi()
      end

      dt = floor(86400 / period) * period
      {:ok, a} = J2.coast(seed, body, dt, 10)
      {:ok, b} = J2.coast(member, body, dt, 10)
      drift = phase.(b) - phase.(a) - (phase.(member) - phase.(seed))

      drift = drift - 360 * round(drift / 360)

      unless abs(drift) <= 0.005 and Enum.max(errors) <= 1.0,
        do: raise("phase preservation failed for #{shell["id"]}")

      if shell["type"] == "planes" and abs(cal["node_rate_deg_s"] * year / 360 - 1) > 1.0e-6,
        do: raise("SSO rate outside tolerance for #{shell["id"]}")

      IO.puts(
        :json.encode(
          Map.merge(cal, %{
            "shell" => shell["id"],
            "drift_deg" => drift,
            "max_residual_m" => Enum.max(errors),
            "altitude_band_km" => Tuple.to_list(Enum.min_max(radii)),
            "design_altitude_km" => shell["altitude_km"]
          })
        )
      )

      Enum.min_max(radii)
    end

  if name == "illumination" do
    for [{_, upper}, {lower, _}] <- Enum.chunk_every(bands, 2, 1, :discard) do
      unless upper < lower, do: raise("twilight shell radius bands overlap")
    end
  end
end
