defmodule Orbital.Conjunction.Screening.Assumptions do
  @moduledoc false
  alias Orbital.Artifact.Encoding
  alias Orbital.Foundation.{Epoch, Matrix}

  def prepare(entries) when is_map(entries) do
    if Enum.all?(entries, &valid?/1) do
      rows =
        for {{name, i}, {:assumed, e}} <- Enum.sort(entries),
            do: [name, i, Encoding.encode_value(e)]

      indexed =
        Enum.reduce(entries, %{}, fn {{name, i}, {:assumed, e}}, acc ->
          Map.update(acc, name, %{i => e}, &Map.put(&1, i, e))
        end)

      {:ok, indexed, Encoding.content_digest(rows)}
    else
      {:error, :invalid_assumed_covariance}
    end
  rescue
    _ in [ArithmeticError, ArgumentError, Protocol.UndefinedError, FunctionClauseError] ->
      {:error, :invalid_assumed_covariance}
  end

  def prepare(_), do: {:error, :invalid_assumed_covariance}

  defp valid?(
         {{name, i},
          {:assumed,
           %{
             matrix_km2: m,
             model_id: id,
             model_digest: digest,
             frame: :rtn_of_object_at_query_epoch,
             query_epoch: %Epoch{} = epoch
           }}}
       ) do
    is_binary(name) and i in [0, 1] and is_binary(id) and String.trim(id) != "" and
      is_binary(digest) and Regex.match?(~r/\A[0-9a-f]{64}\z/, digest) and
      match?({:ok, _}, Epoch.convert(epoch, :tai)) and Matrix.shape?(m, 3, 3) and
      Matrix.transpose(m) == m and match?({:ok, _}, Matrix.cholesky(m, 3))
  end

  defp valid?(_), do: false

  def targets?(indexed, updates) when map_size(indexed) > 0 do
    accepted = Map.new(updates, &{&1["member"], &1})

    Enum.all?(indexed, fn {name, entries} ->
      case accepted[name] do
        nil ->
          false

        u ->
          Enum.all?(entries, fn {i, e} ->
            obj = Enum.at(u["objects"], i)
            {:ok, tai} = Epoch.convert(e.query_epoch, :tai)

            tai.seconds_since_j2000 == u["tca_tai_s"] and
              Enum.any?(
                ~w(position_covariance_present nondefault_covariance),
                &(obj["checks"][&1]["status"] == "failed")
              )
          end)
      end
    end)
  end

  def targets?(_, _), do: true
end
