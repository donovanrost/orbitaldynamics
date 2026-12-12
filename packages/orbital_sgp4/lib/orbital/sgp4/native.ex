defmodule Orbital.Sgp4.Native.V1 do
  @moduledoc false
  @on_load :load
  def load do
    with :ok <- :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_sgp4), ~c"sgp4_v1"), 0),
         1 <- abi_version() do
      {compiler, version, profile, bytes} = build()

      :persistent_term.put({__MODULE__, :build}, %{
        source: "Vallado 2020-07-13 / python-sgp4 2.25",
        compiler: compiler,
        version: version,
        profile: profile,
        model_bytes: bytes
      })
    else
      version when is_integer(version) -> {:error, {:incompatible_abi, version}}
      error -> error
    end
  end

  def build_info, do: :persistent_term.get({__MODULE__, :build})

  def abi_version(), do: :erlang.nif_error(:not_loaded)
  def sample_limit(), do: :erlang.nif_error(:not_loaded)
  def init(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def propagate(_, _), do: :erlang.nif_error(:not_loaded)
  def propagate_dirty(_, _), do: :erlang.nif_error(:not_loaded)
  def batch(_, _, _), do: :erlang.nif_error(:not_loaded)
  def build(), do: :erlang.nif_error(:not_loaded)
end
