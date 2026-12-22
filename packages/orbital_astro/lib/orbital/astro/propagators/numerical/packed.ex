defmodule Orbital.Astro.Propagators.Numerical.Packed do
  @moduledoc """
  Big-endian, version-two wire adapter for the numerical fleet runner. One
  input state occupies 64 bytes, and each indexed work item occupies 16 bytes.
  """
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.{Epoch, StateVector}

  def encode(desc, states, work) do
    with :ok <- Numerical.validate_descriptor(desc),
         :ok <- Numerical.bounded(states, Numerical.limits().states),
         :ok <- Numerical.bounded(work, Numerical.limits().work),
         {:ok, s} <-
           encode_rows(states, fn state ->
             with :ok <- Numerical.validate_state(state, desc), do: {:ok, state_bytes(state)}
           end),
         {:ok, w} <- encode_rows(work, &work_bytes/1),
         do: {:ok, s, w}
  end

  def propagate_many(desc, configs, states, work, opts \\ [])

  def propagate_many(desc, configs, states, work, opts)
      when is_binary(states) and is_binary(work) do
    with {:ok, decoded, jobs} <- decode(desc, states, work),
         {:ok, results} <- Numerical.propagate_many(desc, configs, decoded, jobs, opts) do
      rows = Enum.zip_with(results, jobs, &result_row/2)

      {:ok,
       %{
         status: for({status, _, _, _} <- rows, into: <<>>, do: <<status>>),
         states: IO.iodata_to_binary(Enum.map(rows, &elem(&1, 1))),
         checkpoints: Enum.map(rows, &elem(&1, 2)),
         reasons:
           for({{0, _, _, reason}, i} <- Enum.with_index(rows), into: %{}, do: {i, reason}),
         stm: pack_stm(Keyword.get(opts, :outputs), results, jobs, configs)
       }}
    end
  end

  def propagate_many(_, _, _, _, _), do: {:error, :invalid_table}

  @doc "Decodes the binary64 state table and indexed work table after checking their row bounds."
  def decode(desc, states, work) when is_binary(states) and is_binary(work) do
    with :ok <- Numerical.validate_descriptor(desc),
         :ok <- table_size(states, 64, Numerical.limits().states),
         :ok <- table_size(work, 16, Numerical.limits().work),
         {:ok, decoded} <- decode_states(states, desc, []),
         jobs = for(<<si::32, ci::32, first::32, count::32 <- work>>, do: {si, ci, first, count}) do
      {:ok, decoded, jobs}
    end
  end

  def decode(_, _, _), do: {:error, :invalid_table}

  defp pack_stm([:state, :stm], results, jobs, configs) do
    configs = List.to_tuple(configs)

    items =
      Enum.zip_with(results, jobs, fn result, {_, ci, _, count} ->
        selectors = Map.get(elem(configs, ci), :parameters, [])
        {:ok, width} = Numerical.Variational.width(selectors)

        {bytes, methods} =
          case result do
            {:ok, row} ->
              {for(matrix <- row.stm, value <- matrix, into: <<>>, do: <<value::float-64>>),
               row.partials}

            {:error, _, _} ->
              {:binary.copy(<<0>>, count * width * 48), nil}
          end

        {bytes, %{columns: width, parameters: selectors, partials: methods}}
      end)

    %{
      version: 1,
      data: IO.iodata_to_binary(Enum.map(items, &elem(&1, 0))),
      items: Enum.map(items, &elem(&1, 1))
    }
  end

  defp pack_stm(_, _, _, _), do: nil

  defp table_size(binary, width, limit) do
    cond do
      byte_size(binary) > width * limit -> {:error, :batch_limit}
      rem(byte_size(binary), width) != 0 -> {:error, :invalid_table}
      true -> :ok
    end
  end

  defp result_row({:ok, %{states: states, checkpoint: checkpoint}}, _),
    do: {1, Enum.map(states, &state_bytes/1), checkpoint, nil}

  defp result_row({:error, reason, checkpoint}, {_, _, _, count}),
    do: {0, :binary.copy(<<0::512>>, count), checkpoint, reason}

  defp work_bytes({si, ci, first, count}) do
    if Enum.all?([si, ci, first, count], &(is_integer(&1) and &1 in 0..0xFFFF_FFFF)) do
      {:ok, <<si::32, ci::32, first::32, count::32>>}
    else
      {:error, :invalid_work}
    end
  end

  defp work_bytes(_), do: {:error, :invalid_work}

  defp state_bytes(%{epoch: epoch, position_km: {x, y, z}, velocity_km_s: {vx, vy, vz}}) do
    <<epoch.seconds::signed-64, epoch.femtoseconds::64, x::float-64, y::float-64, z::float-64,
      vx::float-64, vy::float-64, vz::float-64>>
  end

  defp encode_rows(rows, fun) do
    Enum.reduce_while(rows, [], fn row, acc ->
      case fun.(row) do
        {:ok, bytes} -> {:cont, [bytes | acc]}
        error -> {:halt, error}
      end
    end)
    |> case do
      chunks when is_list(chunks) -> {:ok, IO.iodata_to_binary(Enum.reverse(chunks))}
      error -> error
    end
  rescue
    ArgumentError -> {:error, :invalid_table}
  end

  defp decode_states(<<>>, _, acc), do: {:ok, Enum.reverse(acc)}

  defp decode_states(
         <<t::signed-64, fs::64, x::float-64, y::float-64, z::float-64, vx::float-64,
           vy::float-64, vz::float-64, rest::binary>>,
         desc,
         acc
       )
       when fs < 1_000_000_000_000_000 do
    state = %StateVector{
      epoch: Epoch.new!(t, fs, desc.time_scale),
      frame: desc.frame,
      position_km: {x, y, z},
      velocity_km_s: {vx, vy, vz}
    }

    decode_states(rest, desc, [state | acc])
  end

  defp decode_states(_, _, _), do: {:error, :invalid_state_encoding}
end
