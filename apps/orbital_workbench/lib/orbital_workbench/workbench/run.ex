defmodule OrbitalWorkbench.Workbench.Run do
  use Ecto.Schema
  import Ecto.Changeset
  @primary_key {:id, :binary_id, autogenerate: true}
  schema "runs" do
    belongs_to :study, OrbitalWorkbench.Workbench.Study, type: :binary_id
    field :name, :string
    field :kind, :string
    field :status, :string, default: "queued"
    field :phase, :string, default: "Waiting to start"
    field :inputs, :map
    field :result, :map
    field :error, :string
    field :elapsed_ms, :integer
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(run, attrs) do
    run
    |> cast(attrs, [
      :study_id,
      :name,
      :kind,
      :status,
      :phase,
      :inputs,
      :result,
      :error,
      :elapsed_ms
    ])
    |> validate_required([:study_id, :name, :kind, :status, :phase, :inputs])
    |> validate_inclusion(:status, ["queued", "running", "completed", "failed"])
    |> foreign_key_constraint(:study_id)
  end

  def progress_changeset(run, attrs) do
    run
    |> cast(attrs, [:status, :phase, :result, :error, :elapsed_ms])
    |> validate_required([:status, :phase])
    |> validate_inclusion(:status, ["queued", "running", "completed", "failed"])
  end
end
