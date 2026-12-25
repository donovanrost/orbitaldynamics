defmodule Orbital.OrbitData.Catalog.CovariancePolicy do
  @moduledoc "Explicit, digest-identified policy for unavailable catalog covariance."
  alias Orbital.Artifact.Encoding
  @enforce_keys [:declaration, :digest, :matrix_km2]
  defstruct @enforce_keys ++ [:rules, :max_offset_s]
  alias Orbital.Astro.AssumedCovariance

  def parse(%{} = input) do
    {rule, m} = Map.pop(input, "ephemeris", %{"rule" => "nearest"})

    with %{"rule" => "nearest"} <- rule,
         true <- Map.keys(rule) -- ["rule", "max_offset_s"] == [],
         max = rule["max_offset_s"],
         true <- not Map.has_key?(rule, "max_offset_s") or (is_number(max) and max >= 0),
         {:ok, p} <- base(m) do
      declaration = Map.put(m, "ephemeris", rule)

      {:ok,
       %{
         p
         | declaration: declaration,
           digest: Encoding.content_digest(declaration),
           max_offset_s: max
       }}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_covariance_policy}
    end
  end

  def parse(_), do: {:error, :invalid_covariance_policy}

  defp base(%{"model" => "require_supplied"} = m) when map_size(m) == 1, do: policy(m, nil)

  defp base(
         %{
           "model" => "constant_rtn_position_sigma",
           "model_id" => id,
           "sigma_rtn" => [r, t, n],
           "units" => "km"
         } = m
       )
       when map_size(m) == 4 and is_binary(id) do
    if String.valid?(id) and String.trim(id) != "" and
         Enum.all?([r, t, n], &(is_number(&1) and &1 > 0)) do
      matrix = [[r * r, 0, 0], [0, t * t, 0], [0, 0, n * n]]

      if Enum.all?([r * r, t * t, n * n], &(&1 > 0 and &1 <= 1.7976931348623157e308)),
        do: policy(m, matrix),
        else: {:error, :invalid_sigma}
    else
      {:error, :invalid_sigma}
    end
  rescue
    ArithmeticError -> {:error, :invalid_sigma}
  end

  defp base(%{"model" => "calibrated_rules", "rules" => spec} = m) when map_size(m) == 2 do
    parsed =
      if spec == "gp_rtn_rms.v1",
        do: {:ok, AssumedCovariance.bundled()},
        else: AssumedCovariance.parse(spec)

    with {:ok, rules} <- parsed,
         {:ok, policy} <- policy(m, nil),
         do: {:ok, %{policy | rules: rules}}
  end

  defp base(_), do: {:error, :invalid_covariance_policy}

  defp policy(m, matrix),
    do: {:ok, %__MODULE__{declaration: m, digest: nil, matrix_km2: matrix}}
end
