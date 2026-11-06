defmodule OrbitalWorkbench.Repo.Migrations.CreateWorkbench do
  use Ecto.Migration

  def change do
    create table(:spacecraft, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :configuration, :map, null: false
      timestamps(type: :utc_datetime_usec)
    end

    create table(:studies, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :kind, :string, null: false
      add :configuration, :map, null: false
      timestamps(type: :utc_datetime_usec)
    end

    create table(:runs, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :study_id, references(:studies, type: :binary_id), null: false
      add :name, :string, null: false
      add :kind, :string, null: false
      add :status, :string, null: false, default: "queued"
      add :phase, :string, null: false, default: "Waiting to start"
      add :inputs, :map, null: false
      add :result, :map
      add :error, :text
      add :elapsed_ms, :integer
      timestamps(type: :utc_datetime_usec)
    end

    create index(:runs, [:status])
  end
end
