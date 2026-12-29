defmodule MissionReplay.Worker do
  @moduledoc false
  def start do
    {:ok, pid} = Task.Supervisor.start_link()
    Process.unlink(pid)
    pid
  end

  def identity do
    apps =
      ~w(orbital_foundation orbital_astro orbital_events orbital_attitude orbital_link orbital_data_storage orbital_resources orbital_campaign orbital_campaign_evidence orbital_optimization orbital_artifact)a

    modules = for app <- apps, module <- Application.spec(app, :modules), do: module

    beams =
      for m <- [
            MissionReplay,
            MissionReplay.Geometry,
            MissionReplay.Service,
            __MODULE__ | modules
          ] do
        {m, :crypto.hash(:sha256, File.read!(:code.which(m)))}
      end

    libraries =
      for app <- apps, path <- Path.wildcard(Path.join(:code.priv_dir(app), "*.so")) do
        {app, Path.basename(path), :crypto.hash(:sha256, File.read!(path))}
      end

    {:erlang.system_info(:system_architecture), :erlang.system_info(:version), System.version(),
     :crypto.hash(:sha256, :erlang.term_to_binary({beams, libraries}))}
  end

  def run(index, input, barrier) do
    result = MissionReplay.run(input)

    if barrier do
      send(barrier, {:ready, index, self()})

      receive do
        :publish -> :ok
      after
        15_000 -> raise "publication timeout"
      end
    end

    {index, result}
  end
end
