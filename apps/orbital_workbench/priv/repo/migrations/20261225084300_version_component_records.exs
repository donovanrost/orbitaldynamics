defmodule OrbitalWorkbench.Repo.Migrations.VersionComponentRecords do
  use Ecto.Migration
  require Logger
  alias OrbitalWorkbench.Catalog.{Bindings, Component, Store, Intent}

  def up do
    rename table(:components), to: table(:legacy_components)

    create table(:components, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :origin, :string, null: false
      add :record_id, :string, null: false
      add :current_revision, :string, null: false
      add :content_hash, :string
    end

    create unique_index(:components, [:record_id])

    create table(:component_revisions) do
      add :component_id, :binary_id, null: false
      add :record_id, :string, null: false
      add :record_revision, :string, null: false
      add :kind, :string, null: false
      add :record, :text, null: false
      add :bindings, :text, null: false
      add :sha256, :string, null: false
      add :content_hash, :string, null: false
    end

    create unique_index(:component_revisions, [:record_id, :record_revision])
    create index(:component_revisions, [:content_hash])
    create index(:component_revisions, [:component_id])
    flush()
    %{columns: fields, rows: rows} = repo().query!("SELECT * FROM legacy_components")
    {_, generic} = Store.generic()

    parts =
      for row <- rows, into: %{} do
        c = Map.new(Enum.zip(fields, row))
        part = convert!(c, generic)
        repo().insert_all("components", [Store.pointer(part)])

        if part.origin == "team",
          do: repo().insert_all("component_revisions", [Component.revision_row(part)])

        {part.id, part}
      end

    {:ok, _} = Store.compose(parts)

    for [id, json] <-
          repo().query!("SELECT id,assembly FROM spacecraft WHERE assembly IS NOT NULL").rows do
      a = Intent.seed(Jason.decode!(json), parts)
      repo().query!("UPDATE spacecraft SET assembly=? WHERE id=?", [Jason.encode!(a), id])
    end

    drop table(:legacy_components)
  end

  defp convert!(c, generic) do
    sheet = Jason.decode!(c["datasheet"])

    if c["origin"] == "built_in" do
      part =
        Enum.find_value(generic, fn {_, p} ->
          if p.name == c["name"] or (p.kind == "imaging_camera" and c["kind"] == "imaging_camera"),
            do: p
        end)

      unless part &&
               Map.new(sheet, fn {k, v} -> {k, v["value"]} end) ==
                 Map.new(part.record["facts"], fn {k, v} -> {k, v["value"]} end),
             do: raise("unknown or changed built-in")

      %{part | id: c["id"]}
    else
      team(c, sheet)
    end
  rescue
    e -> raise "Cannot convert component #{c["id"]}: #{Exception.message(e)}"
  end

  @units %{
    "nominal_voltage_v" => "V",
    "min_operating_temp_c" => "Cel",
    "max_operating_temp_c" => "Cel",
    "cycle_life" => "{cycle}",
    "surface_figure_error_mrad" => "mrad",
    "spectral_bands" => "{count}",
    "data_rate_mbps" => "Mbit/s",
    "peak_power_w" => "W",
    "max_speed_rpm" => "{rev}/min",
    "jitter_nm" => "N.m",
    "temp_coefficient_pct_c" => "%/K",
    "degradation_pct_year" => "%/a"
  }

  defp team(c, sheet) do
    kind = if c["kind"] == "illumination_mirror", do: "flat_mirror", else: c["kind"]

    template =
      Path.wildcard(
        Path.join(
          Application.app_dir(:orbital_workbench, "priv/catalog/records"),
          "generic.#{kind}_*.json"
        )
      )
      |> List.first()

    unless kind in ~w(flat_mirror battery solar_panel imaging_camera reaction_wheel) and
             template != nil,
           do: raise("unknown kind")

    definitions = Jason.decode!(File.read!(template))["facts"]

    sources =
      Jason.decode!(c["sources"])
      |> Enum.map(fn s -> if is_binary(s), do: Jason.decode!(s), else: s end)

    indexed = Enum.with_index(sources, 1)
    keys = Map.new(indexed, fn {s, i} -> {s["id"], "document_#{i}"} end)

    if map_size(keys) != length(sources) or Map.has_key?(keys, nil),
      do: raise("duplicate or missing document id")

    docs =
      for {s, _} <- indexed, into: %{} do
        doc = %{
          "title" => s["title"],
          "publisher" => "Unknown",
          "origin" => "third_party",
          "revision" => s["revision"] || "undated",
          "document_number" => s["id"]
        }

        {keys[s["id"]], if(s["url"] in [nil, ""], do: doc, else: Map.put(doc, "url", s["url"]))}
      end

    facts =
      for {k, e} <- sheet, into: %{} do
        unless is_map(e) and is_number(e["value"]), do: raise("non-numeric measurement #{k}")

        spec =
          if f = definitions[k],
            do: Map.take(f, ~w(property unit)),
            else: %{"property" => k, "unit" => Map.fetch!(@units, k)}

        {k,
         Map.merge(spec, %{
           "value" => e["value"],
           "type" => "quantity",
           "source" => source(e, keys)
         })}
      end

    losses =
      Enum.reject(
        [
          if(!c["manufacturer"], do: "Unknown manufacturer"),
          if(!c["part_number"], do: "Unknown part number"),
          if(sources != [], do: "Unknown publisher, third-party origin assumed"),
          if(Enum.any?(sources, &(!&1["revision"])), do: "Undated document"),
          if(facts == %{}, do: "No measurements supplied"),
          if(Enum.any?(facts, fn {_, f} -> f["source"]["transcription"] == "assumed" end),
            do: "Unlocated measurements treated as assumptions"
          ),
          if(c["revision"], do: "Original part revision #{c["revision"]}"),
          if(sheet != %{}, do: "Original verification flags retained in source notes")
        ],
        &is_nil/1
      )

    Logger.info(Jason.encode!(%{component: c["id"], conversion_notes: losses}))

    facts =
      if facts == %{},
        do: %{
          "catalog_status" => %{
            "type" => "text",
            "property" => "catalog_status",
            "value" => "No measurements supplied",
            "source" => %{"transcription" => "assumed", "basis" => "Empty catalog entry."}
          }
        },
        else: facts

    record = %{
      "id" => "team." <> c["id"],
      "schema_contract" => "component_record.v1",
      "record_revision" => "1",
      "kind" => kind,
      "part" => %{
        "name" => c["name"],
        "manufacturer" => c["manufacturer"] || "Unknown",
        "part_number" => c["part_number"] || "Unknown"
      },
      "documents" => docs,
      "facts" => facts,
      "curation" => %{
        "transcribed_by" => "Workbench team",
        "transcribed_on" => String.slice(c["inserted_at"], 0, 10)
      },
      "notes" => Enum.join(Enum.reject([c["notes"] | losses], &is_nil/1), "\n")
    }

    {:ok, bs} = Bindings.build(record, nil)
    Component.new(c["id"], "team", record, bs)
  end

  defp source(e, keys) do
    ref = e["source"] || %{}

    doc =
      if ref["document"],
        do: Map.fetch!(keys, ref["document"]),
        else: if(map_size(keys) == 1, do: hd(Map.values(keys)))

    page = String.trim(to_string(ref["page"]))

    s =
      if ref["document"] && page != "" do
        %{"transcription" => "transcribed", "locator" => %{"page" => page}}
      else
        %{
          "transcription" => "assumed",
          "basis" =>
            "No fact locator. Part documents #{Jason.encode!(Enum.sort(Map.keys(keys)))}."
        }
      end

    s = if doc, do: Map.put(s, "document", doc), else: s
    Map.put(s, "note", Jason.encode!(Map.take(e, ~w(source verified))))
  end
end
