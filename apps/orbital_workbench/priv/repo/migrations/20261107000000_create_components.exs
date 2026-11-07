defmodule OrbitalWorkbench.Repo.Migrations.CreateComponents do
  use Ecto.Migration

  def change do
    create table(:components, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :kind, :string, null: false
      add :name, :string, null: false
      add :manufacturer, :string
      add :part_number, :string
      add :revision, :string
      # "built_in" parts ship with the workbench and are read-only; "team" parts are yours.
      add :origin, :string, null: false, default: "team"

      # field id => %{"value" => …, "source" => %{"document" => id, "page" => …} | nil, "verified" => bool}
      add :datasheet, :map, null: false, default: %{}
      # [%{"id", "title", "revision", "url"}]
      add :sources, {:array, :map}, null: false, default: []
      add :notes, :text
      timestamps(type: :utc_datetime_usec)
    end

    create index(:components, [:kind])

    alter table(:spacecraft) do
      # %{"bus" => %{…}, "parts" => [%{"id", "component_id", "quantity", "placement"}]}; nil for designs not built from parts.
      add :assembly, :map
    end
  end
end
