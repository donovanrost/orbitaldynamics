defmodule Orbital.MissionReference.Design.Replay do
  @moduledoc "Seals the selected catalog at baseline and checks the effective planning inputs at replay."
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.MissionReference.Design.Study

  @states %{
    "battery" => {"initial_wh", "battery_energy_wh"},
    "data_storage" => {"initial_bit", "data_storage_bit"},
    "thermal" => {"initial_temperature_k", "thermal_temperature_k"},
    "reaction_wheels" => {"initial_momentum_nms", "wheel_momentum_nms"}
  }

  @doc "Reject lossy cell-state handoffs through the reduced energy ledger."
  def require_energy_state!(row) do
    for config <- [row["configuration"], row["assumptions"], row["assumptions"]["battery"]] do
      if config["generation"]["electrical"] ||
           config["generation_assumptions"]["configuration"]["electrical"],
         do: raise(ArgumentError, "Wh-only handoff does not support electrical arrays")
    end

    if row["configuration"]["storage"] == "equivalent_circuit" or
         row["assumptions"]["storage"] == "equivalent_circuit" or
         row["assumptions"]["battery"]["storage"] == "equivalent_circuit",
       do: raise(ArgumentError, "Wh-only handoff cannot carry circuit SOC and polarization")
  end

  def baseline(mission, study, opts) do
    inputs = %{"mission" => mission, "study" => study, "service_unavailable_asset_ids" => []}

    if Map.has_key?(study, "spacecraft_designs") do
      {m, s, refs, static} =
        Study.expand!(mission, study, Keyword.put(opts, :include_static, true))

      authored =
        Map.new(mission["assets"], fn a ->
          {a["id"], Enum.sort(Map.keys(a["payloads"] || %{}))}
        end)

      hardware =
        Map.take(study, ~w(spacecraft_designs operating_conditions))
        |> Map.merge(%{
          "catalog" => extract(opts[:catalog_snapshot], refs),
          "static" => static,
          "authored_payloads" => authored,
          "provenance_sha256" => Encoding.content_digest(refs)
        })

      {Map.merge(inputs, %{"mission" => m, "study" => s, "hardware" => hardware}), refs}
    else
      Study.require_effective!(study)

      if opts[:catalog_snapshot],
        do: raise(ArgumentError, "catalog_snapshot requires spacecraft_designs")

      {inputs, nil}
    end
  end

  def attach(report, nil), do: report
  def attach(report, refs), do: Map.put(report, "design_provenance", refs)

  def verify!(source, report) do
    Study.require_effective!(source["study"])

    case {Map.fetch(source, "hardware"), Map.fetch(report, "design_provenance")} do
      {:error, :error} -> :ok
      {{:ok, h}, {:ok, refs}} when is_map(h) and is_map(refs) -> verify_design!(source, h, refs)
      _ -> raise ArgumentError, "hardware and design provenance must occur together"
    end

    assets = Map.new(source["mission"]["assets"], &{&1["id"], &1["payloads"]})
    requests = Map.new(source["mission"]["requests"], &{&1["id"], &1["model"]})

    for a <- report["activities"] do
      id = a["asset_id"]
      model = requests[a["request_id"]]

      unless Map.has_key?(assets[id] || %{}, model),
        do: raise(ArgumentError, "activity asset #{id} does not own requested payload #{model}")
    end

    :ok
  rescue
    e in [
      KeyError,
      BadMapError,
      FunctionClauseError,
      Protocol.UndefinedError,
      MatchError,
      BadBooleanError,
      ArithmeticError
    ] ->
      raise ArgumentError, "invalid hardware source extract: #{Exception.message(e)}"
  end

  defp verify_design!(source, h, refs) do
    catalog = restore(h["catalog"])

    for {id, ref} <- refs do
      unless Encoding.content_digest(h["spacecraft_designs"][id]) ===
               ref["compilation"]["design"]["sha256"],
             do: raise(ArgumentError, "design selection mismatch for #{id}")

      unless Encoding.content_digest(h["operating_conditions"][id]) === ref["conditions_sha256"],
        do: raise(ArgumentError, "conditions mismatch for #{id}")
    end

    unless extract(catalog, refs) === h["catalog"],
      do: raise(ArgumentError, "catalog pin or extract mismatch")

    mission =
      update_in(source["mission"], ["assets"], fn assets ->
        Enum.map(assets, fn a ->
          id = a["id"]
          keys = Map.fetch!(h["authored_payloads"], id)

          if refs[id] do
            a |> Map.delete("dry_mass_kg") |> Map.put("payloads", Map.take(a["payloads"], keys))
          else
            a
          end
        end)
      end)

    study =
      Enum.reduce(refs, source["study"], fn {id, ref}, s ->
        s =
          if h["static"][id]["resources"] != [],
            do: update_in(s, ["resources", "assets"], &Map.delete(&1, id)),
            else: s

        if ref["study_binding"]["mode_loads"] do
          update_in(s, ["path_constraints", "assets", id, "modes"], fn modes ->
            Map.new(modes, fn {k, v} -> {k, Map.delete(v, "power_load_w")} end)
          end)
        else
          s
        end
      end)

    {expected, rebuilt} =
      baseline(
        mission,
        Map.merge(study, Map.take(h, ~w(spacecraft_designs operating_conditions))),
        catalog_snapshot: catalog
      )

    unless rebuilt === refs and expected["hardware"] === h,
      do: raise(ArgumentError, "hardware compilation or provenance mismatch")

    s =
      Enum.reduce(refs, expected["study"], fn {id, _}, s ->
        if source["execution"] && h["static"][id]["resources"] != [] do
          ledger = source["execution"]["last_update"]["assets"][id]

          update_in(s, ["resources", "assets", id], fn rows ->
            Enum.map(rows, fn
              %{"model" => "thermal_network"} = row ->
                Orbital.MissionReference.Design.NetworkState.reset(row, ledger)

              row ->
                require_energy_state!(row)
                {field, key} = Map.fetch!(@states, row["model"])
                put_in(row, ["configuration", field], Map.fetch!(ledger[key], row["id"]))
            end)
          end)
        else
          s
        end
      end)

    unless expected["mission"] === source["mission"] and s === source["study"],
      do: raise(ArgumentError, "effective hardware fields differ from sealed design")
  end

  defp extract(catalog, refs) do
    selections = Enum.flat_map(refs, fn {_, ref} -> ref["compilation"]["selections"] end)

    %{
      "dataset" => Dataset.to_map(catalog.dataset),
      "records" =>
        items(selections, "component", "record_revision", catalog.records, catalog.record_origins),
      "bindings" =>
        items(
          selections,
          "binding",
          "binding_revision",
          catalog.bindings,
          catalog.binding_origins
        )
    }
  end

  defp items(selections, field, rev, values, origins) do
    selections
    |> Enum.map(&{&1[field]["id"], &1[field][rev]})
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.map(fn key ->
      %{"value" => Map.fetch!(values, key), "origin" => Map.fetch!(origins, key)}
    end)
  end

  defp restore(c) do
    {:ok, dataset} = Dataset.from_map(c["dataset"])
    {records, ro} = index(c["records"], "record_revision")
    {bindings, bo} = index(c["bindings"], "binding_revision")

    %{
      dataset: dataset,
      records: records,
      bindings: bindings,
      record_origins: ro,
      binding_origins: bo
    }
  end

  defp index(items, rev) do
    Enum.reduce(items, {%{}, %{}}, fn %{"value" => v, "origin" => o}, {values, origins} ->
      key = {v["id"], v[rev]}
      {Map.put(values, key, v), Map.put(origins, key, o)}
    end)
  end
end
