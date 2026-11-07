defmodule OrbitalWorkbench.Repo.Migrations.UniqueBuiltInComponents do
  use Ecto.Migration

  # Built-in parts are seeded by name; concurrent seeding once inserted them twice.
  def up do
    execute("""
    DELETE FROM components
    WHERE origin = 'built_in'
      AND rowid NOT IN (SELECT MIN(rowid) FROM components WHERE origin = 'built_in' GROUP BY name)
    """)

    create unique_index(:components, [:name],
             where: "origin = 'built_in'",
             name: :components_built_in_name_index
           )
  end

  def down, do: drop(index(:components, [:name], name: :components_built_in_name_index))
end
