defmodule Orbital.Astro.Environment.NRLMSISE00.Native do
  @moduledoc "Optional caller-built Rust implementation of the NRLMSISE-00 drag density kernel."
  @nifs [loaded: 0, kernel: 8]

  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def loaded, do: :erlang.nif_error(:msis_nif_not_loaded)

  def available? do
    loaded()
  rescue
    ErlangError -> false
  end

  defp kernel(_, _, _, _, _, _, _, _), do: :erlang.nif_error(:msis_nif_not_loaded)

  def density(day, sec, z, lat, lon, lst, c, f, ap, nominal) do
    {storm, indices} =
      case ap do
        {daily, current, lag3, lag6, lag9, mean12_33, mean36_57} ->
          {true,
           {daily * 1.0, current * 1.0, lag3 * 1.0, lag6 * 1.0, lag9 * 1.0, mean12_33 * 1.0,
            mean36_57 * 1.0}}

        a ->
          {false, {a * 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0}}
      end

    kernel(
      day * 1.0,
      sec * 1.0,
      z * 1.0,
      {lat * 1.0, lon * 1.0, lst * 1.0},
      {c * 1.0, f * 1.0},
      indices,
      storm,
      nominal * 1.0
    )
  rescue
    ArgumentError -> {:error, :nonphysical_msis_profile}
  end
end
