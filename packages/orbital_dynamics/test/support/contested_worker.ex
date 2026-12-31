defmodule Contested.Worker do
  @moduledoc false
  def identity do
    apps =
      ~w(orbital_mission_analysis orbital_contacts orbital_replanning orbital_replanning_evidence orbital_timeline orbital_activity orbital_governance orbital_review)a

    extra = for app <- apps, module <- Application.spec(app, :modules), do: module

    beams =
      for m <- [
            Contested,
            Contested.Repair,
            __MODULE__,
            Orbital.Campaign.Planner.TestSupport,
            Orbital.Campaign.Planner.LocalSearchSupport | extra
          ],
          do: {m, :crypto.hash(:sha256, File.read!(:code.which(m)))}

    native =
      for app <- apps,
          path <- Path.wildcard(Path.join(:code.priv_dir(app), "*.so")),
          do: {app, Path.basename(path), :crypto.hash(:sha256, File.read!(path))}

    {MissionReplay.Worker.identity(), digest({beams, native})}
  end

  def digest(term), do: :crypto.hash(:sha256, :erlang.term_to_binary(term, [:deterministic]))

  def run(index, job, observer) do
    {us, result} = :timer.tc(Contested, :run, [job])

    if observer do
      send(observer, {:ready, self(), digest(result)})

      receive do
        :deliver -> :ok
      after
        15000 -> raise "delivery barrier expired"
      end
    end

    {index, digest(job), result, us, :erlang.memory(:total)}
  end

  def assemble(inputs, replies) do
    sorted = Enum.sort_by(replies, &elem(&1, 0))
    expected = Enum.with_index(inputs, fn job, i -> {i, digest(job), job.name} end)
    actual = Enum.map(sorted, fn {i, key, result, _, _} -> {i, key, result.name} end)
    if expected != actual, do: raise(ArgumentError, "incomplete or mismatched replay")
    Enum.map(sorted, &elem(&1, 2))
  end
end
