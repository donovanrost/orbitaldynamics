defmodule Orbital.Sgp4.TrajectoryProvider do
  @moduledoc "Offline TLE and OMM trajectory source with per-epoch TEME reduction."
  alias Orbital.Astro.Environment.SourceBoundProvider
  alias Orbital.Foundation.{Frame, Epoch, StateVector}
  alias Orbital.OrbitData.{Tle, Sgp4Elements}
  alias Orbital.Sgp4
  @behaviour Orbital.Astro.Trajectory.Provider

  @impl true
  def initial_state?, do: false

  @impl true
  def evaluate(%{"format" => format, "source" => text} = spec, ctx, times)
      when map_size(spec) == 2 and is_binary(text) do
    epochs = Enum.map(times, &Epoch.add(ctx.epoch, &1))
    frame = Frame.earth_inertial_j2000()

    with {:ok, elements} <- elements(format, text),
         {:ok, model} <- Sgp4.init(elements),
         {:ok, timeline} <- SourceBoundProvider.timeline(ctx.environment),
         {:ok, result} <- Sgp4.Batch.propagate([model], epochs, frame: frame, policy: timeline) do
      if result.status == :binary.copy(<<0>>, length(times)) do
        values =
          for <<x::float-little, y::float-little, z::float-little, u::float-little,
                v::float-little, w::float-little <- result.states>>,
              do: {{x, y, z}, {u, v, w}}

        states =
          Enum.zip_with(values, epochs, fn {r, v}, t -> StateVector.new!(r, v, t, frame) end)

        {:ok, states,
         %{
           "format" => format,
           "source_sha256" => Orbital.Artifact.Encoding.sha256_hex(text),
           "gravity" => "wgs72",
           "mode" => "improved",
           "transform" => "teme_itrf_eme2000",
           "environment" =>
             Map.take(
               SourceBoundProvider.provenance(ctx.environment),
               ~w(content_sha256 dataset_semantic_sha256)
             )
         }}
      else
        {:error, :sgp4_propagation_failed}
      end
    end
  end

  def evaluate(_, _, _), do: {:error, :invalid_gp_source}

  defp elements("tle", text) do
    with {:ok, record} <- Tle.decode(text), do: {:ok, record.elements}
  end

  defp elements("omm", text) do
    case Orbital.Ccsds.Omm.decode(text) do
      {:ok, %{segments: [_]} = message} -> Sgp4Elements.from_omm(message)
      {:ok, _} -> {:error, :omm_segment_count}
      error -> error
    end
  end

  defp elements(_, _), do: {:error, :invalid_gp_format}
end
