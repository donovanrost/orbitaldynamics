defmodule Orbital.MissionAnalysis.Models.Registry do
  @moduledoc """
  Trusted modules registered by loaded applications under :mission_models and
  :mission_path_checks. Resolve full ids and their unique final segments without
  converting manifest input to atoms. Build once per manifest.
  """
  alias Orbital.MissionAnalysis.{Models.FixedAttitude, Path.Checks.Angular}

  def models, do: index([FixedAttitude | registered(:mission_models)])
  def checks, do: index([Angular | registered(:mission_path_checks)])

  defp registered(key) do
    for {app, _, _} <- Application.loaded_applications(),
        module <- Application.get_env(app, key, []),
        do: module
  end

  def index(modules) do
    Enum.reduce(modules, %{}, fn module, acc ->
      id = module.id()

      unless is_binary(id) and Regex.match?(~r/^[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)+\z/, id),
        do: raise(ArgumentError, "invalid mission plugin id")

      Enum.reduce([id, short(module)], acc, fn name, map ->
        if Map.has_key?(map, name), do: raise(ArgumentError, "ambiguous mission plugin #{name}")
        Map.put(map, name, module)
      end)
    end)
  end

  def short(module), do: module.id() |> String.split(".") |> List.last()

  def resolve!(index, name),
    do:
      Map.get(index, name) ||
        raise(ArgumentError, "unsupported reference model: #{inspect(name)}")
end
