defmodule OrbitalWorkbench.Catalog.Store do
  @moduledoc "Immutable team revisions and the packaged public catalog."
  import Ecto.Query
  alias OrbitalWorkbench.Repo
  alias OrbitalWorkbench.Catalog.{Bindings, Cache, Component}
  alias Orbital.Components.Catalog

  def generic do
    Cache.fetch(:generic, :files, fn ->
      root = Application.app_dir(:orbital_workbench, "priv/catalog")

      files =
        Map.new(Path.wildcard(root <> "/*/*.json"), &{Path.relative_to(&1, root), File.read!(&1)})

      {:ok, layer} =
        Catalog.layer(files, %{
          "id" => "generic",
          "namespaces" => ["generic"],
          "distribution" => "public"
        })

      {:ok, s} = Catalog.compose([layer])

      parts =
        for {{id, _}, r} <- s.records, into: %{} do
          bs =
            Enum.filter(Catalog.bindings(s), &(&1["component"]["id"] == id))
            |> Enum.sort_by(& &1["id"])

          <<uuid::binary-size(16), _::binary>> = :crypto.hash(:sha256, id)
          {id, Component.new(Ecto.UUID.load!(uuid), "built_in", r, bs)}
        end

      {layer, parts}
    end)
  end

  def all do
    pointers =
      Repo.all(
        from c in "components",
          order_by: c.id,
          select: {c.id, c.record_id, c.current_revision, c.content_hash}
      )

    Cache.fetch(:parts, pointers, fn ->
      {_, generic} = generic()
      ids = Map.new(pointers, fn {id, r, _, _} -> {r, id} end)

      built =
        for {r, c} <- generic, id = Map.get(ids, r, c.id), into: %{}, do: {id, %{c | id: id}}

      hashes = for {_, _, _, h} <- pointers, h != nil, do: h

      team =
        Repo.all(
          from r in "component_revisions",
            where: r.content_hash in ^hashes,
            select: {r.component_id, r.record, r.bindings}
        )

      Enum.reduce(team, built, fn {id, r, b}, acc ->
        Map.put(acc, id, Component.new(id, "team", Jason.decode!(r), Jason.decode!(b)))
      end)
    end)
  end

  def key(parts), do: for({id, c} <- parts, do: {id, c.sha256}) |> Enum.sort()

  def snapshot(parts) do
    {:ok, s} = validated_snapshot(parts)
    s
  end

  defp validated_snapshot(parts), do: Cache.fetch(:snapshot, key(parts), fn -> compose(parts) end)

  def inspect_snapshot(c) do
    name = if c.origin == "team", do: "team", else: "generic"
    distribution = if c.origin == "team", do: "restricted", else: "public"

    {:ok, layer} =
      Catalog.layer(files([c]), %{
        "id" => name,
        "namespaces" => [name],
        "distribution" => distribution
      })

    {:ok, snapshot} = Catalog.compose([layer])
    snapshot
  end

  defp files(parts) do
    for c <- parts,
        {dir, item} <- [{"records", c.record} | Enum.map(c.bindings, &{"bindings", &1})],
        into: %{},
        do: {"#{dir}/#{item["id"]}.json", Component.bytes(item)}
  end

  def compose(parts) do
    {layer, _} = generic()

    files = files(for {_, c} <- parts, c.origin == "team", do: c)

    if files == %{} do
      Catalog.compose([layer])
    else
      with {:ok, team} <- Catalog.layer(files, %{"id" => "team", "namespaces" => ["team"]}),
           do: Catalog.compose([layer, team])
    end
  end

  def history(%{origin: "built_in"} = c), do: [c.revision]

  def history(c),
    do:
      Repo.all(
        from r in "component_revisions",
          where: r.component_id == ^c.id,
          order_by: [desc: r.id],
          select: r.record_revision
      )

  def save(old, %{"record" => r} = attrs) when is_map(r) do
    id = if old, do: old.id, else: Ecto.UUID.generate()
    rev = if old, do: to_string(String.to_integer(old.revision) + 1), else: "1"

    record =
      Map.merge(r, %{
        "id" => "team." <> id,
        "record_revision" => rev,
        "schema_contract" => "component_record.v1"
      })

    cond do
      old && r["kind"] != old.kind ->
        {:error, "Component kind cannot change."}

      old && r["record_revision"] != old.revision ->
        {:error, "This part changed. Reload its latest revision."}

      true ->
        choices =
          if old && is_nil(attrs["selections"]),
            do: Component.selections(old),
            else: attrs["selections"]

        with {:ok, bs} <- Bindings.build(record, choices) do
          c = Component.new(id, "team", record, bs)

          Repo.transaction(fn ->
            if old do
              {n, _} =
                Repo.update_all(
                  from(p in "components",
                    where: p.id == ^id and p.current_revision == ^old.revision
                  ),
                  set: [current_revision: rev, content_hash: c.sha256]
                )

              if n == 0, do: Repo.rollback("This part changed. Reload its latest revision.")
            else
              Repo.insert_all("components", [pointer(c)])
            end

            Repo.insert_all("component_revisions", [Component.revision_row(c)])

            case validated_snapshot(all()) do
              {:ok, _} -> c
              {:error, issues} -> Repo.rollback(issues)
            end
          end)
        end
    end
  end

  def save(_, _), do: {:error, "Expected a component record."}

  def pointer(c),
    do: %{
      id: c.id,
      origin: c.origin,
      record_id: c.record["id"],
      current_revision: c.revision,
      content_hash: if(c.origin == "team", do: c.sha256)
    }
end
