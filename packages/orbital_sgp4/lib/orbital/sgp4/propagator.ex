defmodule Orbital.Sgp4.Propagator do
  @moduledoc "Study backend for scenarios initialized from SGP4 mean elements."
  @behaviour Orbital.Astro.Propagator
  alias Orbital.Sgp4
  alias Orbital.Sgp4.Error
  alias Orbital.OrbitData.Tle
  alias Orbital.Foundation.{Epoch, Trajectory}
  alias Orbital.Astro.Scenario

  @impl true
  def id, do: "sgp4"

  @impl true
  def capabilities do
    %{
      backend: :native,
      force_models: [:sgp4],
      numerical_methods: [:vallado_sgp4_sdp4],
      supports_batching: false,
      supports_events: false,
      supports_maneuvers: false
    }
  end

  @impl true
  def scenario_from_tle(id, spacecraft, text, opts) do
    with {:ok, record} <- Tle.decode(text),
         do: Sgp4.scenario(id, spacecraft, record.elements, opts)
  end

  @impl true
  def propagate(%Scenario{} = s, opts) do
    with :ok <- validate(s),
         {:ok, m} <-
           Sgp4.init(
             s.mean_elements,
             model_options(s.metadata, opts)
           ),
         {:ok, initial} <- Sgp4.state_at(m, s.mean_elements.epoch),
         true <- s.initial_state == initial,
         {:ok, states} <- states(s, m, Keyword.take(opts, [:frame, :policy])) do
      {:ok,
       %Trajectory{
         scenario_id: s.id,
         states: states,
         assumptions: %{
           force_model: :sgp4,
           gravity: m.gravity,
           mode: m.mode,
           frame: hd(states).frame.name,
           epoch_scale: :utc,
           position_unit: :kilometer,
           velocity_unit: :kilometer_per_second,
           implementation: m.build
         }
       }}
    else
      false -> Error.invalid(:inconsistent_initial_state)
      error -> error
    end
  end

  defp model_options(metadata, opts) do
    settings = Map.get(metadata, "sgp4", %{})

    gravity =
      Enum.find(
        [:wgs72, :wgs72old, :wgs84],
        &(Atom.to_string(&1) == Map.get(settings, "gravity", "wgs72"))
      )

    mode =
      Enum.find(
        [:improved, :afspc],
        &(Atom.to_string(&1) == Map.get(settings, "mode", "improved"))
      )

    Keyword.merge([gravity: gravity, mode: mode], Keyword.take(opts, [:gravity, :mode]))
  end

  defp validate(%{metadata: %{"sgp4" => settings}}) when not is_map(settings),
    do: Error.invalid(:invalid_sgp4_settings)

  defp validate(%{mean_elements: nil}), do: Error.invalid(:missing_mean_elements)
  defp validate(%{maneuvers: [_ | _]}), do: Error.invalid(:unsupported_maneuvers)
  defp validate(%{central_body: %{name: :earth}}), do: :ok
  defp validate(_), do: Error.invalid(:unsupported_central_body)

  defp states(s, m, opts) do
    Scenario.sample_times(s.duration_s, s.output_step_s, :stream)
    |> Enum.reduce_while({:ok, []}, fn seconds, {:ok, acc} ->
      epoch = Epoch.shift(s.initial_state.epoch, seconds)

      case Sgp4.state_at(m, epoch, opts) do
        {:ok, state} -> {:cont, {:ok, [state | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, reversed} -> {:ok, Enum.reverse(reversed)}
      error -> error
    end
  end
end
