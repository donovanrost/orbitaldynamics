defmodule Orbital.Radiation.Mission do
  @moduledoc """
  Accumulate trapped-particle dose over independent phases. Supply a
  trajectory or bounded Source, both prepared models, and a label per phase.
  A duration override repeats the sampled mean exposure. Gaps between phases
  carry no dose. External spectra are applied once to the whole mission.
  """
  alias Orbital.Radiation.{Dose, TrappedFlux}

  @electron [
    0.04,
    0.1,
    0.25,
    0.5,
    0.75,
    1.0,
    1.5,
    2.0,
    2.5,
    3.0,
    3.5,
    4.0,
    4.5,
    4.99984375,
    5.49984375,
    5.99984375,
    6.49984375,
    6.99984375
  ]
  @proton [
    0.1,
    0.2,
    0.4,
    0.6,
    0.8,
    1.0,
    2.0,
    4.0,
    6.0,
    8.0,
    10.0,
    15.0,
    20.0,
    30.0,
    50.0,
    60.0,
    80.0,
    100.0,
    200.0,
    400.0
  ]
  defp refine(nodes) do
    # The two widest AP8 intervals control the deep proton tail.
    for(
      [a, b] <- Enum.chunk_every(nodes, 2, 1, :discard),
      n = if(a >= 100, do: 16, else: 4),
      i <- 0..(n - 1),
      do: a + (b - a) * i / n
    ) ++
      [List.last(nodes)]
  end

  @doc "Default sampling energies in MeV."
  def energies(:electron), do: refine(@electron)
  def energies(:proton), do: refine(@proton)

  def dose(prepared, [_ | _] = phases, opts \\ []) do
    opts = Keyword.validate!(opts, external: [], truncate: false)
    fold_opts = Keyword.take(opts, [:truncate])

    results =
      Enum.map(phases, fn phase ->
        {e, p} = fluence(phase)

        sources =
          for f <- [e, p] do
            %{
              label: f.provenance["model"],
              fluence: f,
              duration_s: Map.get(phase, :duration_s, f.duration_s)
            }
          end

        Map.put(Dose.fold(prepared, sources, fold_opts), :label, phase.label)
      end)

    external =
      case opts[:external] do
        [] -> []
        sources -> Dose.fold(prepared, sources, fold_opts).sources
      end

    %{
      phases: results,
      external: external,
      dose_rad: Dose.sum(results ++ external),
      depths_mm_al: prepared.depths_mm_al,
      depths_g_cm2: prepared.depths_g_cm2,
      provenance:
        Dose.identify("mission", %{
          "response" => prepared.provenance,
          "phases" =>
            Enum.map(results, fn phase ->
              %{"label" => to_string(phase.label), "ref" => phase.provenance["ref"]}
            end),
          "external" => Enum.map(external, & &1.provenance["ref"])
        })
    }
  end

  @doc "Return both sampled fluences before optional duration scaling."
  def fluence(%{electron: electron, proton: proton, source: source} = phase) do
    unless electron.provenance["species"] == "electron" and
             proton.provenance["species"] == "proton",
           do: raise(ArgumentError, "expected electron and proton maps")

    opts = Map.take(phase, [:step_s, :earth_orientation]) |> Map.to_list()

    TrappedFlux.paired_fluence(
      {electron, Map.get_lazy(phase, :electron_mev, fn -> energies(:electron) end)},
      {proton, Map.get_lazy(phase, :proton_mev, fn -> energies(:proton) end)},
      source,
      opts
    )
  end
end
