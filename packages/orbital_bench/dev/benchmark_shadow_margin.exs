# Run export from orbital_mission_reference and compare from orbital_propagators_nx.
# Both modes take a scratch file path. Compare writes one column-major input per size.
case System.argv() do
  ["export", path] ->
    alias Orbital.MissionReference.ReferenceMission
    mission = ReferenceMission.load!("priv/studies/reference_illumination.json")
    prepared = ReferenceMission.prepare!(mission)
    [asset] = prepared.assets

    rows =
      for state <- asset.trajectory.states do
        {:ok, env} = Orbital.Astro.SphericalScene.environment_at(prepared.context, state)

        for x <- Tuple.to_list(state.position_km) ++ Tuple.to_list(env.sun_direction),
            into: <<>>,
            do: <<x::float-native-64>>
      end

    File.write!(path, rows)

  ["compare", path] ->
    # Compile Nx definitions only on the compare entry point.
    Code.require_file("shadow_margin_nx.exs", __DIR__)
    ShadowMarginNx.compare(path)
end
