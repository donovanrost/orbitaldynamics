defmodule Orbital.EstimationStudy.TrackingInput do
  @moduledoc """
  Offline tracking intake. References resolve only through the caller's trusted
  map of opaque identifiers to local paths. Noise sigmas use native observable
  units. No measurements escape until parsing and digest verification succeed.
  """
  alias Orbital.Ccsds.Tdm
  alias Orbital.Ccsds.Tdm.Decoder
  alias Orbital.EstimationStudy.TrackingInputSpec
  alias Orbital.Foundation.SurfaceSite

  def load(input, noise, files \\ %{}, options \\ []) do
    with [] <- TrackingInputSpec.issues(input),
         {:ok, chunks} <- resolve(input["tdm"], files) do
      sites =
        Map.new(input["stations"], fn s ->
          {Tdm.participant_key(s["participant"]),
           SurfaceSite.new!(s["station_id"], s["latitude_deg"], s["longitude_deg"],
             altitude_km: s["altitude_km"],
             minimum_elevation_deg: Map.get(s, "minimum_elevation_deg", 0)
           )}
        end)

      ratio = input["turnaround"]

      legs =
        Map.new(input["ionosphere"] || [], fn row ->
          {if(row["leg"] == "uplink", do: :uplink, else: :downlink), row}
        end)

      ion =
        if input["ionosphere"] do
          Map.new(legs, fn {key, row} ->
            spec =
              if row["stec_tecu"],
                do: {:stec, row["stec_tecu"]},
                else:
                  {:vtec, row["vtec_tecu"], {:single_layer, row["height_km"], row["radius_km"]}}

            {key, spec}
          end)
        end

      carriers = for {key, %{"carrier_hz" => hz}} <- legs, into: %{}, do: {key, hz}

      opts = [
        ionosphere: ion,
        carrier_hz: if(map_size(carriers) > 0, do: carriers),
        turnaround: if(ratio, do: {ratio["numerator"], ratio["denominator"]}),
        spacecraft: input["spacecraft"],
        noise: noise,
        km_per_ru: options[:km_per_ru],
        scaling: %{"half" => :half, "round_trip" => :round_trip}[input["two_way_scaling"]]
      ]

      with {:ok, rows, pin} <- decode(chunks, input, sites, opts) do
        pin =
          if options[:km_per_ru], do: Map.put(pin, "km_per_ru", options[:km_per_ru]), else: pin

        {:ok, rows, pin}
      end
    else
      [%{"message" => message} = issue | _] ->
        pointer = Orbital.Artifact.Spec.issue_pointer(issue, input)
        error(pointer, message)

      other ->
        other
    end
  rescue
    e in File.Error -> error("/tdm/ref", e.reason)
  end

  defp resolve(%{"content" => bytes}, _), do: {:ok, [bytes]}

  defp resolve(%{"ref" => ref}, files) do
    case Map.fetch(files, ref) do
      {:ok, path} when is_binary(path) -> {:ok, File.stream!(path, 65_536)}
      _ -> error("/tdm/ref", :unresolved_reference)
    end
  end

  # Feed and hash exactly the same bytes. Continue hashing after parse failure
  # so a bad pin is distinguishable from a malformed authenticated message.
  defp decode(chunks, input, sites, opts) do
    src = input["tdm"]
    format = %{"kvn" => :kvn, "xml" => :xml}[src["format"]] || :auto
    state = %{header: nil, segment: nil, groups: [], metadata: [], scaled: false}
    sink = fn event, acc -> event(event, acc, input, sites, opts) end
    initial = {:ok, Decoder.new(format: format), state}

    {hash, result} =
      Enum.reduce(chunks, {:crypto.hash_init(:sha256), initial}, fn chunk, {hash, result} ->
        next =
          case result do
            {:ok, decoder, acc} -> Decoder.feed(decoder, chunk, acc, sink)
            err -> err
          end

        {:crypto.hash_update(hash, chunk), next}
      end)

    digest = hash |> :crypto.hash_final() |> Base.encode16(case: :lower)

    with true <- is_nil(src["sha256"]) or src["sha256"] == digest,
         {:ok, decoder, acc} <- result,
         {:ok, final} <- Decoder.finish(decoder, acc, sink) do
      finish(final, input, digest)
    else
      false -> error("/tdm/sha256", :sha256_mismatch)
      {:error, %Orbital.Ccsds.ParseError{} = e} -> error("/tdm", e, e.segment)
      other -> other
    end
  end

  defp event(_, {:error, _} = err, _, _, _), do: err
  defp event({:header, h}, acc, _, _, _), do: %{acc | header: h}
  defp event({:segment, _, seg}, acc, _, _, _), do: %{acc | segment: seg}

  defp event({:observations, _, rows}, acc, _, _, _),
    do: update_in(acc.segment.observations, &[rows | &1])

  defp event({:segment_end, i, _}, acc, input, sites, opts) do
    seg = %{acc.segment | observations: :lists.append(Enum.reverse(acc.segment.observations))}
    tr = Tdm.tracking(seg)

    scaled =
      tr.path_type in [:two_way, :three_way] and
        Enum.any?(seg.observations, fn {k, _, _} ->
          k in ~w(RANGE DOPPLER_INSTANTANEOUS DOPPLER_INTEGRATED)
        end)

    cond do
      tr.time_system != input["time_system"] or
          not match?({:ok, _}, Orbital.Ccsds.Epoch.resolve_scale(tr.time_system)) ->
        error("/time_system", :invalid_time_system, i)

      tr.path_1 != nil or tr.path_2 != nil ->
        error("/tdm", :unsupported_path, i)

      scaled and is_nil(opts[:scaling]) ->
        error("/two_way_scaling", :required, i)

      true ->
        spacecraft = Tdm.participant_key(input["spacecraft"])
        participants = Map.values(tr.participants)
        ground = Enum.reject(participants, &(Tdm.participant_key(&1) == spacecraft))
        missing = Enum.find(ground, &(not Map.has_key?(sites, Tdm.participant_key(&1))))
        segment_sites = Map.new(ground, &{&1, sites[Tdm.participant_key(&1)]})

        with nil <- missing,
             {:ok, ms} <- Orbital.Estimation.Tdm.measurements(seg, segment_sites, opts) do
          metadata =
            Map.filter(seg.metadata, fn {k, _} ->
              String.starts_with?(k, ~w(DATA_QUALITY TRANSMIT_DELAY_ RECEIVE_DELAY_ CORRECTION))
            end)

          %{
            acc
            | segment: nil,
              groups: [{i, ms} | acc.groups],
              metadata: [metadata | acc.metadata],
              scaled: acc.scaled or scaled
          }
        else
          name when is_binary(name) -> error("/stations", {:unknown_participant, name}, i)
          {:error, {:unknown_participant, _} = reason} -> error("/spacecraft", reason, i)
          {:error, reason} -> error("/tdm", reason, i)
        end
    end
  end

  defp finish({:error, _} = err, _, _), do: err

  defp finish(acc, input, digest) do
    if input["two_way_scaling"] && !acc.scaled do
      error("/two_way_scaling", :unused, 0)
    else
      pin =
        Map.take(
          input,
          ~w(producer trust_boundary spacecraft time_system two_way_scaling stations turnaround ionosphere)
        )
        |> Map.merge(%{
          "format" => "tdm",
          "sha256" => digest,
          "ref" => input["tdm"]["ref"],
          "originator" => acc.header.originator,
          "creation_date" => acc.header.creation_date,
          "message_id" => acc.header.message_id,
          "segments" => Enum.reverse(acc.metadata)
        })
        |> Map.reject(fn {_, v} -> is_nil(v) end)

      rows =
        Enum.reduce(acc.groups, [], fn {i, ms}, tail ->
          track = "#{digest}/#{i}"
          Enum.reduce(Enum.reverse(ms), tail, &[%{&1 | track_id: track} | &2])
        end)

      {:ok, rows, pin}
    end
  end

  defp error(pointer, reason, segment \\ nil),
    do: {:error, %{pointer: pointer, reason: reason, segment: segment}}
end
