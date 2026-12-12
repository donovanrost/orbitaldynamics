defmodule Orbital.Studies.Manifest.Kind do
  @moduledoc "Execution hook for manifest kinds with their own validated inputs and products."
  alias Orbital.Artifact.Encoding
  @callback kind() :: String.t()
  @callback run(map(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}

  def dispatch(path, opts) do
    with {:ok, bytes} <- File.read(path), {:ok, source} <- JSON.decode(bytes) do
      case source do
        %{"kind" => kind} ->
          handlers =
            Application.loaded_applications()
            |> Enum.flat_map(fn {app, _, _} ->
              Application.get_env(app, :study_manifest_kinds, [])
            end)

          case Enum.find(handlers, &(&1.kind() == kind)) do
            nil ->
              {:error, {:unknown_study_kind, kind}}

            handler ->
              handler.run(
                source,
                Path.dirname(Path.expand(path)),
                Keyword.put(opts, :manifest_sha256, Encoding.sha256_hex(bytes))
              )
          end

        %{} ->
          with {:ok, manifest} <- Orbital.Studies.Manifest.from_decoded_file(source, path, bytes),
               do: {:propagation, manifest}

        _ ->
          {:error, {:invalid_json, :expected_object}}
      end
    end
  end
end
