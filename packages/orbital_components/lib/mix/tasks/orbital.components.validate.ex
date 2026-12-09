defmodule Mix.Tasks.Orbital.Components.Validate do
  @shortdoc "Validate a component catalog directory against the bundled catalog"
  @moduledoc "Run mix orbital.components.validate DIR --layer ID --namespace NS (repeat --namespace as needed)."
  use Mix.Task
  alias Orbital.Components.Catalog
  alias Orbital.Components.Catalog.Layer

  def run(args) do
    Mix.Task.run("app.config")
    {opts, paths} = OptionParser.parse!(args, strict: [layer: :string, namespace: :keep])
    unless length(paths) == 1, do: Mix.raise(@moduledoc)
    root = hd(paths)

    unless File.lstat!(root).type == :directory,
      do: Mix.raise("Expected catalog directory: #{root}")

    declaration = %{"id" => opts[:layer], "namespaces" => Keyword.get_values(opts, :namespace)}
    files = read_files!(root)

    with {:ok, layer} <- Catalog.layer(files, declaration),
         {:ok, _snapshot} <- Catalog.compose([Catalog.builtin(), layer]) do
      Enum.each(Enum.sort(layer.record_digests), fn {{id, revision}, digest} ->
        Mix.shell().info("#{id} #{revision} #{digest}")
      end)

      Mix.shell().info(
        "Validated #{map_size(layer.records)} records and #{map_size(layer.bindings)} bindings"
      )
    else
      {:error, issues} ->
        Enum.each(issues, fn i ->
          Mix.shell().error("#{i["layer"]} #{i["file"]} #{i["path"]} #{i["message"]}")
        end)

        Mix.raise("Invalid component catalog")
    end
  end

  defp entries!(dir), do: File.ls!(dir) |> Enum.reject(&String.starts_with?(&1, "."))

  defp read_files!(root) do
    {files, _} =
      Enum.reduce(entries!(root), {%{}, 0}, fn group, acc ->
        dir = Path.join(root, group)

        unless group in ~w(records bindings documents) and File.lstat!(dir).type == :directory,
          do: Mix.raise("Unexpected catalog entry: #{dir}")

        Enum.reduce(entries!(dir), acc, fn name, {files, total} ->
          relative = Path.join(group, name)
          path = Path.join(root, relative)
          stat = File.lstat!(path)

          unless Layer.valid_path?(relative) and stat.type == :regular,
            do: Mix.raise("Invalid member: #{relative}")

          limit = min(Layer.file_limit(relative), Layer.max_bytes() - total)

          unless map_size(files) < Layer.max_files() and stat.size <= limit,
            do: Mix.raise("Catalog exceeds size limit at #{relative}")

          bytes =
            File.open!(path, [:read, :binary], fn io ->
              case IO.binread(io, stat.size + 1) do
                :eof when stat.size == 0 -> ""
                bytes when is_binary(bytes) and byte_size(bytes) == stat.size -> bytes
                _ -> Mix.raise("File changed or could not be read: #{relative}")
              end
            end)

          {Map.put(files, relative, bytes), total + byte_size(bytes)}
        end)
      end)

    files
  end
end
