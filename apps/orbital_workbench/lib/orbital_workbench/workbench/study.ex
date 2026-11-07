defmodule OrbitalWorkbench.Workbench.Study do
  use Ecto.Schema
  import Ecto.Changeset
  @primary_key {:id, :binary_id, autogenerate: true}
  schema "studies" do
    field :name, :string
    field :kind, :string
    field :configuration, :map
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(study, attrs) do
    study
    |> cast(attrs, [:name, :kind, :configuration])
    |> validate_required([:name, :kind, :configuration])
    |> validate_inclusion(:kind, ["illumination", "operations", "mission"])
    |> validate_length(:name, max: 80)
  end
end
