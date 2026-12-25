defmodule Orbital.Astro.ReferenceData.Policy do
  @moduledoc "Deterministic, per-study reference-data quality policy."
  defstruct [:settings]

  @actions ~w(allow warn fail)
  @limit %{
    "type" => "object",
    "additionalProperties" => false,
    "required" => ~w(max_days on_exceed),
    "properties" => %{
      "max_days" => %{"type" => "number", "minimum" => 0},
      "on_exceed" => %{"enum" => ~w(warn fail)}
    }
  }

  def schema do
    object(%{
      "as_of" => %{"type" => "string", "format" => "date"},
      "earth_orientation" =>
        object(%{
          "predicted" => %{"enum" => @actions},
          "formal_error" =>
            object(
              Map.new(Orbital.Astro.EarthOrientation.Uncertainty.quantities(), fn key ->
                {key,
                 %{
                   @limit
                   | "required" => ~w(max on_exceed),
                     "properties" => %{
                       "max" => @limit["properties"]["max_days"],
                       "on_exceed" => @limit["properties"]["on_exceed"]
                     }
                 }}
              end)
            ),
          "prediction_lead" => @limit,
          "snapshot_age" => @limit
        }),
      "space_weather" =>
        object(
          Map.new(
            ~w(missing predicted_daily predicted_monthly unclassified),
            &{&1, %{"enum" => @actions}}
          )
        ),
      "leap_seconds" => object(%{"beyond_expiry" => %{"enum" => @actions}}),
      "catalog" => object(%{"element_age" => @limit}),
      "sgp4_elements" => object(%{"element_age" => @limit})
    })
  end

  defp object(properties),
    do: %{"type" => "object", "properties" => properties, "additionalProperties" => false}

  def parse(input) do
    with :ok <- validate(input, schema(), "reference_data_policy"),
         :ok <- check_as_of(input) do
      settings =
        input
        |> Map.update(
          "earth_orientation",
          %{"predicted" => "warn"},
          &Map.put_new(&1, "predicted", "warn")
        )
        |> Map.update(
          "leap_seconds",
          %{"beyond_expiry" => "warn"},
          &Map.put_new(&1, "beyond_expiry", "warn")
        )

      {:ok, %__MODULE__{settings: settings}}
    end
  end

  defp check_as_of(%{"earth_orientation" => %{"snapshot_age" => _}} = input) do
    if Map.has_key?(input, "as_of"),
      do: :ok,
      else: {:error, {:missing_field, "reference_data_policy.as_of"}}
  end

  defp check_as_of(_), do: :ok

  defp validate(value, %{"properties" => props} = spec, path) when is_map(value) do
    missing = Map.get(spec, "required", []) -- Map.keys(value)

    case missing do
      [] ->
        Enum.reduce_while(value, :ok, fn {k, v}, _ ->
          case Map.fetch(props, k) do
            {:ok, child} ->
              case validate(v, child, path <> "." <> k) do
                :ok -> {:cont, :ok}
                error -> {:halt, error}
              end

            :error ->
              {:halt, {:error, {:invalid_field, path}}}
          end
        end)

      [key | _] ->
        {:error, {:missing_field, path <> "." <> key}}
    end
  end

  defp validate(value, %{"enum" => options}, path) do
    if value in options, do: :ok, else: {:error, {:invalid_field, path}}
  end

  defp validate(value, %{"format" => "date"}, path) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, _} -> :ok
      _ -> {:error, {:invalid_field, path}}
    end
  end

  defp validate(value, %{"type" => "number"}, _) when is_number(value) and value >= 0, do: :ok
  defp validate(_, _, path), do: {:error, {:invalid_field, path}}
end
