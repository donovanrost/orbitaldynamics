defmodule Orbital.Coverage.Native do
  @moduledoc false
  @nifs [scan: 5]
  def scan(_, _, _, _, _), do: :erlang.nif_error(:nif_not_loaded)

  def load!(
        path \\ Path.expand(
          "../../../native/coverage/target/release/liborbital_coverage",
          __DIR__
        )
      ) do
    case :erlang.load_nif(String.to_charlist(Path.expand(path)), 0) do
      :ok ->
        :ok

      {:error, {:reload, _}} ->
        :ok

      {:error, {_, reason}} ->
        raise "build orbital_coverage/native/coverage and load its library: #{reason}"
    end
  end
end
