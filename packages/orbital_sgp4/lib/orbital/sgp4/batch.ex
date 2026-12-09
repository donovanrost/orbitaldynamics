defmodule Orbital.Sgp4.Batch do
  @moduledoc """
  Evaluate an object tile on a common absolute UTC grid. The returned states binary holds
  object-major, little-endian float64 x,y,z,vx,vy,vz. Status has one unsigned byte per
  sample in the same order. Failed samples contain six canonical quiet NaNs.
  """
  alias Orbital.Sgp4
  alias Orbital.Sgp4.Native
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Astro.FrameTransform

  def propagate(models, epochs, opts \\ []) when is_list(models) and is_list(epochs) do
    with true <- Enum.all?(models, &match?(%Sgp4{handle: h} when is_reference(h), &1)),
         true <-
           Enum.all?(
             epochs,
             &match?(%Epoch{scale: :utc, seconds_since_j2000: s} when is_number(s), &1)
           ),
         {:ok, rotations} <-
           rotations(epochs, Keyword.get(opts, :frame, Frame.teme()), opts[:policy]) do
      times = for e <- epochs, into: <<>>, do: <<e.seconds_since_j2000::float-native-64>>
      {states, status} = Native.batch(Enum.map(models, & &1.handle), times, rotations)
      {:ok, %{states: states, status: status, shape: {length(models), length(epochs), 6}}}
    else
      false -> {:error, :invalid_batch}
      error -> error
    end
  end

  defp rotations(epochs, target, policy) do
    if target == Frame.teme() do
      {:ok, <<>>}
    else
      Enum.reduce_while(epochs, {:ok, <<>>}, fn epoch, {:ok, acc} ->
        case FrameTransform.prepare(Frame.teme(), target, epoch, policy) do
          {:ok, r} ->
            {a, b, c} = r.matrix

            bytes =
              for {x, y, z} <- [a, b, c, r.omega],
                  into: <<>>,
                  do: <<x::float-native-64, y::float-native-64, z::float-native-64>>

            {:cont, {:ok, <<acc::binary, bytes::binary>>}}

          error ->
            {:halt, error}
        end
      end)
    end
  end
end
