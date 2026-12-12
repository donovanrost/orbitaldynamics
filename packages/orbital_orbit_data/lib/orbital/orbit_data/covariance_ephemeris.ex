defmodule Orbital.OrbitData.CovarianceEphemeris do
  @moduledoc "CCSDS OPM/OEM covariance seeds and multi-epoch OEM projections in native km and seconds."
  alias Orbital.Astro.StateCovariance
  alias Orbital.Astro.Propagators.Numerical.Covariance, as: Arc
  alias Orbital.Ccsds.{Covariance, Epoch, Header, Oem, Segment}
  alias Orbital.Foundation.{Frame, Matrix, StateVector}

  @doc "Import one covariance block with its segment metadata and matching nominal state. Rotating RTN requires chief acceleration in km/s²."
  def seed(%Covariance{} = block, %Segment{} = segment, %StateVector{} = state, opts \\ []) do
    meta = segment.metadata
    name = block.cov_ref_frame || meta["REF_FRAME"]
    date = block.epoch || get_in(segment.blocks, [:state, "EPOCH"])

    with {:ok, frame} <- Orbital.Ccsds.Frame.resolve(meta["REF_FRAME"], meta["CENTER_NAME"]),
         true <- frame == state.frame and is_binary(date),
         {:ok, epoch} <- Epoch.to_epoch(date, meta["TIME_SYSTEM"]),
         true <- epoch == state.epoch,
         {:ok, %{matrix: matrix}} <- Orbital.OrbitData.Covariance.from_packed(block),
         {:ok, c} <- StateCovariance.new(state, {:covariance, matrix}) do
      cond do
        name == meta["REF_FRAME"] ->
          {:ok, c}

        name in ~w(RTN RIC RSW_ROTATING RSW_INERTIAL) ->
          kin = if name == "RSW_INERTIAL", do: :inertial, else: :rotating

          StateCovariance.from_local(
            %{c | axes: :rtn, kinematics: kin},
            state,
            opts[:acceleration]
          )

        true ->
          {:error, :unsupported_covariance_frame}
      end
    else
      false -> {:error, :covariance_binding}
      e -> e
    end
  end

  @doc "Build an OEM from propagated Cartesian samples. OEM carries the Cartesian marginal of augmented states."
  def oem(
        %Arc{trajectory: tr, covariances: covs},
        %{object_name: name, object_id: id, originator: org, creation_date: created},
        opts \\ []
      ) do
    states = tr.states

    with [first | _] <- states,
         {:ok, label} <- label(first.frame),
         true <- length(covs) == length(states),
         true <-
           Enum.chunk_every(states, 2, 1, :discard)
           |> Enum.all?(fn [a, b] ->
             a.epoch.seconds_since_j2000 < b.epoch.seconds_since_j2000
           end),
         {:ok, blocks} <- blocks(states, covs, label, opts) do
      samples =
        Enum.map(states, fn s ->
          [
            Epoch.format(s.epoch, 12)
            | Tuple.to_list(s.position_km) ++ Tuple.to_list(s.velocity_km_s)
          ]
          |> List.to_tuple()
        end)

      meta = %{
        "OBJECT_NAME" => name,
        "OBJECT_ID" => id,
        "CENTER_NAME" => "EARTH",
        "REF_FRAME" => label,
        "TIME_SYSTEM" => String.upcase(to_string(first.epoch.scale)),
        "START_TIME" => elem(hd(samples), 0),
        "STOP_TIME" => elem(List.last(samples), 0)
      }

      {:ok,
       %Oem{
         header: %Header{creation_date: created, originator: org},
         segments: [%Segment{metadata: meta, samples: samples, covariances: blocks}]
       }}
    else
      [] -> {:error, :empty_ephemeris}
      false -> {:error, :invalid_covariance_ephemeris}
      e -> e
    end
  end

  defp label(frame) do
    cond do
      frame == Frame.earth_inertial_j2000() -> {:ok, "EME2000"}
      frame == Frame.gcrf() -> {:ok, "GCRF"}
      true -> {:error, :unsupported_oem_frame}
    end
  end

  defp blocks(states, covs, label, opts) do
    Enum.zip(states, covs)
    |> Enum.reduce_while({:ok, []}, fn {s, c}, {:ok, acc} ->
      with true <- s.frame == c.frame and s.epoch == c.epoch and c.axes == :cartesian,
           {:ok, c, name} <- local(c, s, label, opts) do
        p = c.factor |> Enum.take(6) |> Matrix.covariance() |> Matrix.pack() |> List.flatten()

        {:cont,
         {:ok,
          [
            %Covariance{
              epoch: Epoch.format(s.epoch, 12),
              cov_ref_frame: name,
              values: List.to_tuple(p)
            }
            | acc
          ]}}
      else
        false -> {:halt, {:error, :covariance_binding}}
        e -> {:halt, e}
      end
    end)
    |> case do
      {:ok, rev} -> {:ok, Enum.reverse(rev)}
      e -> e
    end
  end

  defp local(c, s, label, opts) do
    case opts[:covariance_frame] do
      nil ->
        {:ok, c, label}

      {:rtn, kin} when kin in [:inertial, :rotating] ->
        a = if is_function(opts[:acceleration], 1), do: opts[:acceleration].(s)

        with {:ok, rotated} <- StateCovariance.to_local(c, s, :rtn, kin, a),
             do: {:ok, rotated, if(kin == :inertial, do: "RSW_INERTIAL", else: "RSW_ROTATING")}

      _ ->
        {:error, :unsupported_covariance_frame}
    end
  end
end
