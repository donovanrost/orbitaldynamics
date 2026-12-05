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
  def model_keywords, do: keywords(Environment.model_capabilities())

  @doc "The `allOf` keyword for the declared environment provider capabilities."
  @spec provider_keywords() :: map()
  def provider_keywords, do: keywords(Environment.provider_capabilities())

  defp keywords(capabilities) do
    %{
      "allOf" =>
        for %{"id" => id, "known_limits" => limits} <- capabilities do
          %{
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
        end
    }
  end
end
