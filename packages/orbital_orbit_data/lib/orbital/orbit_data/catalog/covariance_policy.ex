defmodule Orbital.OrbitData.Catalog.CovariancePolicy do
  @moduledoc "Explicit, digest-identified policy for unavailable catalog covariance."
  alias Orbital.Artifact.Encoding
  @enforce_keys [:declaration, :digest, :matrix_km2]
  defstruct @enforce_keys ++ [:rules]
  alias Orbital.Astro.AssumedCovariance

  def parse(%{"model" => "require_supplied"} = m) when map_size(m) == 1, do: policy(m, nil)

  def parse(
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

  def parse(%{"model" => "calibrated_rules", "rules" => spec} = m) when map_size(m) == 2 do
    parsed =
      if spec == "gp_rtn_rms.v1",
        do: {:ok, AssumedCovariance.bundled()},
        else: AssumedCovariance.parse(spec)

    with {:ok, rules} <- parsed,
         {:ok, policy} <- policy(m, nil),
         do: {:ok, %{policy | rules: rules}}
  end

  def parse(_), do: {:error, :invalid_covariance_policy}

  defp policy(m, matrix),
    do: {:ok, %__MODULE__{declaration: m, digest: Encoding.content_digest(m), matrix_km2: matrix}}
end
