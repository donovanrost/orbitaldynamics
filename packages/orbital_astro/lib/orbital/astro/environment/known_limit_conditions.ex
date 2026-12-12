defmodule Orbital.Astro.Environment.KnownLimitConditions do
  @moduledoc """
  JSON Schema conditions that pin each declared environment model and provider capability's
  `known_limits` to the value its producer declares for the capability `id`.

  Built lazily from `Orbital.Astro.Environment.model_capabilities/0` and
  `provider_capabilities/0` each time a capability spec's schema is exported.
  """

  alias Orbital.Artifact.StableIdValidation
  alias Orbital.Astro.Environment

  @doc "The `allOf` keyword for the declared environment model capabilities."
  @spec model_keywords() :: map()
  def model_keywords do
    # Explicit study vectors still use the fixed-direction artifact contract.
    keywords([Environment.fixed_sun_direction({1, 0, 0}) | Environment.model_capabilities()])
  end

  @doc "The `allOf` keyword for the declared environment provider capabilities."
  @spec provider_keywords() :: map()
  def provider_keywords, do: keywords(Environment.provider_capabilities())

  defp keywords(capabilities) do
    %{
      "allOf" =>
        Enum.flat_map(capabilities, fn %{"id" => id, "known_limits" => limits} ->
          condition = %{
            "if" => %{
              "properties" => %{
                "id" => %{
                  "type" => "string",
                  "pattern" => StableIdValidation.pattern(),
                  "const" => id
                }
              }
            },
            "then" => %{"properties" => %{"known_limits" => %{"const" => limits}}}
          }

          if id in [
               "environment.earth_rotation.constant_rate",
               "environment.provider.earth_rotation.constant_rate"
             ] do
            legacy = %{
              "required" => ["geometry_model"],
              "properties" => %{
                "geometry_model" => %{"const" => "simplified_spherical_earth_rotation"}
              }
            }

            [
              put_in(condition, ["if", "properties", "parameters"], %{"not" => legacy}),
              condition
              |> put_in(["if", "properties", "parameters"], legacy)
              |> put_in(
                ["then", "properties", "known_limits", "const"],
                Environment.legacy_rotation_limits()
              )
            ]
          else
            [condition]
          end
        end)
    }
  end
end
