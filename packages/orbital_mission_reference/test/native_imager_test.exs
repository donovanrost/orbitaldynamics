defmodule Orbital.MissionReference.NativeImagerTest do
  use ExUnit.Case, async: false
  @moduletag :integration

  @tag timeout: 120_000
  test "imager replay and angular holds need no reflector library" do
    platform = build("../orbital_mission_analysis/native/platform", "orbital_platform")
    batch = build("../orbital_astro/native/j2_batch", "orbital_j2_batch")
    {:ok, peer, _} = :peer.start_link(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})

    try do
      :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
      {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_mission_reference])

      assert :ok =
               :peer.call(
                 peer,
                 Orbital.MissionReference.NativeReplayFixture,
                 :run,
                 [platform, batch],
                 90_000
               )
    after
      :peer.stop(peer)
    end
  end

  defp build(directory, name) do
    {_, 0} = System.cmd(Path.expand(directory <> "/build"), [], stderr_to_stdout: true)
    Path.expand(directory <> "/target/release/lib" <> name)
  end
end
