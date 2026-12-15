defmodule OrbitalWorkbench.Workbench do
  @moduledoc "Saved designs, reproducible study definitions, and immutable run inputs."
  import Ecto.Query
  alias OrbitalWorkbench.Repo
  alias OrbitalWorkbench.Workbench.{Spacecraft, Study, Run, Configuration}
  alias Orbital.MissionReference.ReferenceMission

  @run_summary_fields [
    :id,
    :study_id,
    :name,
    :kind,
    :status,
    :phase,
    :error,
    :elapsed_ms,
    :inserted_at
  ]

  def list_spacecraft,
    do: Repo.all(from s in Spacecraft, order_by: [asc: s.inserted_at, asc: s.id])

  def list_studies, do: Repo.all(from s in Study, order_by: [asc: s.inserted_at, asc: s.id])

  def list_runs,
    do:
      Repo.all(
        from r in Run,
          order_by: [desc: r.inserted_at],
          limit: 30,
          select: ^@run_summary_fields
      )

  def get_run!(id), do: Repo.get!(Run, id)

  @doc """
  A study's runs, newest first, each with its captured inputs and a few outcome figures.

  Results are megabytes (tracks, samples), so the outcome is read inside SQLite rather than
  decoding them; inputs are small enough to load whole.
  """
  def run_history(study_id) do
    Repo.all(
      from r in Run,
        where: r.study_id == ^study_id,
        order_by: [desc: r.inserted_at],
        select: %{
          run: map(r, ^(@run_summary_fields ++ [:inputs])),
          library_version: fragment("json_extract(?, '$.library_version')", r.result),
          stage_count: fragment("json_array_length(?, '$.stages')", r.result),
          initial_scheduled: fragment("json_array_length(?, '$.stages[0].activities')", r.result),
          completed_services:
            fragment(
              "json_extract(?, '$.operations.execution.simulated_completion_count')",
              r.result
            )
        }
    )
  end

  @doc "A run without its inputs or result, for progress updates."
  def get_run_summary!(id),
    do: Repo.one!(from r in Run, where: r.id == ^id, select: ^@run_summary_fields)

  def get_spacecraft!(id), do: Repo.get!(Spacecraft, id)
  def get_study!(id), do: Repo.get!(Study, id)
  def subscribe, do: Phoenix.PubSub.subscribe(OrbitalWorkbench.PubSub, "runs")

  def broadcast(run),
    do: Phoenix.PubSub.broadcast(OrbitalWorkbench.PubSub, "runs", {:run_updated, run.id})

  def template(name),
    do:
      ReferenceMission.load!(
        Application.app_dir(:orbital_workbench, "priv/examples/#{name}.json")
      )

  def ensure_examples! do
    # Seeding is explicit and idempotent; application startup never recreates user data.
    OrbitalWorkbench.Catalog.ensure_built_ins!()

    Repo.transaction(fn ->
      if Repo.aggregate(Spacecraft, :count) == 0 do
        %Spacecraft{}
        |> Spacecraft.changeset(%{
          name: "Helios · reference mirror",
          configuration: hd(template("reference_illumination")["assets"])
        })
        |> Repo.insert!()
      end

      if Repo.aggregate(Study, :count) == 0 do
        for {name, kind, config} <- [
              {"Illumination feasibility", "illumination",
               %{"mission" => template("reference_illumination")}},
              {"Payload outage & recovery", "operations",
               %{
                 "mission" => template("reflect_like_assessment_reference"),
                 "planning" => template("reflect_like_assessment_planning"),
                 "scenario" => template("reflect_like_assessment_operations")
               }}
            ] do
          %Study{}
          |> Study.changeset(%{name: name, kind: kind, configuration: config})
          |> Repo.insert!()
        end
      end
    end)
  end

  @doc "Adds the larger synthetic demo without changing existing studies."
  def ensure_large_example! do
    Repo.transaction(fn ->
      mission = template("large_illumination")

      Enum.find(
        list_studies(),
        &(get_in(&1.configuration, ["mission", "mission_id"]) == mission["mission_id"])
      ) ||
        %Study{}
        |> Study.changeset(%{
          name: "Fleet illumination · 12 spacecraft / 36 requests",
          kind: "illumination",
          configuration: %{"mission" => mission}
        })
        |> Repo.insert!()
    end)
  end

  def editable_study?(%Study{kind: "illumination", configuration: %{"mission" => mission}}),
    do: length(mission["requests"] || []) == 1

  def editable_study?(_), do: false

  def save_spacecraft(id, params) do
    craft = if id, do: get_spacecraft!(id), else: %Spacecraft{}
    base = craft.configuration || hd(template("reference_illumination")["assets"])

    attrs =
      if craft.assembly,
        do: %{
          name: Configuration.name!(params),
          configuration: OrbitalWorkbench.Catalog.configuration(craft)
        },
        else: Configuration.spacecraft(params, base)

    craft
    |> Spacecraft.changeset(attrs)
    |> Repo.insert_or_update()
  rescue
    e in ArgumentError -> {:error, Exception.message(e)}
  end

  @doc "Copies a complete design, retaining its assembly and references to catalog components."
  def duplicate_spacecraft(%Spacecraft{} = craft) do
    %Spacecraft{}
    |> Spacecraft.changeset(%{
      name: String.slice("#{craft.name} (copy)", 0, 80),
      configuration: OrbitalWorkbench.Catalog.configuration(craft),
      assembly: craft.assembly
    })
    |> Repo.insert()
  end

  def create_study(params), do: save_study(%Study{}, params)

  @doc "Replaces an illumination study's definition. Existing runs keep their captured inputs."
  def update_study(id, params) do
    study = get_study!(id)

    if editable_study?(study),
      do: save_study(study, params),
      else: {:error, "This study uses a bundled definition and can't be edited here"}
  rescue
    e in [Ecto.NoResultsError, Ecto.Query.CastError] -> {:error, Exception.message(e)}
  end

  defp save_study(study, params) do
    craft = get_spacecraft!(params["spacecraft_id"])
    mission = Configuration.mission(params, craft, template("reference_illumination"))
    # Run library validation at the boundary before saving an executable definition.
    ReferenceMission.prepare!(mission)

    study
    |> Study.changeset(%{
      name: Configuration.name!(params),
      kind: "illumination",
      configuration: %{
        "mission" => mission,
        "spacecraft_design" => %{
          "id" => craft.id,
          "name" => craft.name,
          "updated_at" => DateTime.to_iso8601(craft.updated_at)
        }
      }
    })
    |> Repo.insert_or_update()
  rescue
    e in [ArgumentError, Ecto.NoResultsError, Ecto.Query.CastError] ->
      {:error, Exception.message(e)}
  end

  def start_run(study_id) do
    study = get_study!(study_id)

    with {:ok, captured} <- captured_inputs(study),
         do: insert_run(study, captured)
  end

  # Mission studies compile against their designs' current parts at the moment a run starts.
  defp captured_inputs(%Study{kind: "mission"} = study),
    do: OrbitalWorkbench.Missions.run_inputs(study)

  defp captured_inputs(study), do: {:ok, study.configuration}

  defp insert_run(study, captured) do
    inputs =
      Map.merge(captured, %{
        "library_version" => to_string(Application.spec(:orbital_astro, :vsn)),
        "workbench_version" => to_string(Application.spec(:orbital_workbench, :vsn)),
        "runtime" => %{"elixir" => System.version(), "erlang_otp" => System.otp_release()},
        "captured_at" => DateTime.to_iso8601(DateTime.utc_now())
      })

    with {:ok, run} <-
           %Run{}
           |> Run.changeset(%{
             study_id: study.id,
             name: study.name,
             kind: study.kind,
             inputs: inputs
           })
           |> Repo.insert() do
      if Application.get_env(:orbital_workbench, :run_queue, true),
        do: OrbitalWorkbench.RunQueue.enqueue()

      broadcast(run)
      {:ok, run}
    end
  end

  def update_run!(run, attrs) do
    updated = run |> Run.progress_changeset(attrs) |> Repo.update!()
    broadcast(updated)
    updated
  end

  def run_directory(id) do
    root = Application.get_env(:orbital_workbench, :artifact_directory, Path.expand("var/runs"))
    Path.join(root, id)
  end
end
