defmodule Orbital.OrbitData.Catalog.Reader do
  @moduledoc false
  alias Orbital.Ccsds
  alias Orbital.Foundation.{Epoch, StateVector}
  alias Orbital.OrbitData.{Covariance, Ephemeris, Sgp4Elements, Tle}
  alias Orbital.OrbitData.Catalog.{Entry, Identity}

  def declaration(%{format: fmt} = d) when fmt in [:tle, :omm, :gp_json, :opm, :oem] do
    ns = d[:namespace]
    primary = d[:primary]
    options = Map.get(d, :options, [])

    with true <- Map.keys(d) -- [:format, :namespace, :primary, :options] == [],
         true <-
           (Identity.namespace?(ns) and is_nil(primary)) or
             (fmt != :tle and is_nil(ns) and match?({:ok, _}, Identity.validate(primary))),
         {:ok, opts} <- options(fmt, options) do
      {:ok, %{format: fmt, namespace: ns, primary: primary, options: opts}}
    else
      _ -> {:error, :invalid_member_declaration}
    end
  end

  def declaration(_), do: {:error, :invalid_member_declaration}

  defp options(:tle, opts) when is_list(opts) do
    with true <- Keyword.keyword?(opts) and Keyword.keys(opts) == Enum.uniq(Keyword.keys(opts)),
         {:ok, opts} <- Keyword.validate(opts, checksum: :verify, trailing: :reject),
         true <- opts[:checksum] in [:verify, :record] and opts[:trailing] in [:keep, :reject],
         do: {:ok, opts}
  end

  defp options(:omm, [profile: :gp_producer] = opts), do: {:ok, opts}

  defp options(:opm, [convention: c] = opts) when c in [:iau_2006_2000a, :iau_1976_1980],
    do: {:ok, opts}

  defp options(:oem, [default: pair] = opts) do
    if Ephemeris.valid_binding?(pair), do: {:ok, opts}, else: :error
  end

  defp options(_, []), do: {:ok, []}
  defp options(_, _), do: :error

  def json(d),
    do:
      %{
        "format" => Atom.to_string(d.format),
        "namespace" => d.namespace,
        "primary" => d.primary && Identity.json(d.primary),
        "options" =>
          Map.new(d.options, fn
            {:default, {method, degree}} -> {"default", [to_string(method), degree]}
            {k, v} -> {Atom.to_string(k), Atom.to_string(v)}
          end)
      }
      |> Map.reject(fn {_, v} -> is_nil(v) end)

  def reduce(name, bytes, %{format: :tle} = d, acc, fun),
    do: {Enum.reduce(tle(name, bytes, d), acc, fun), %{}}

  def reduce(name, bytes, %{format: :opm} = d, acc, fun) do
    result =
      if String.valid?(bytes),
        do: Ccsds.Opm.decode(bytes),
        else: {:error, %Ccsds.ParseError{reason: :invalid_encoding}}

    case result do
      {:ok, _} = ok -> {fun.(record(ok, 0, name, d), acc), %{}}
      {:error, e} -> {fun.(failure(name, d, e), acc), %{}}
    end
  end

  def reduce(name, bytes, %{format: :oem} = d, acc, fun) do
    with {:ok, msg} <- Ccsds.Oem.decode(bytes),
         {:ok, e} <- Ephemeris.new(msg, d.options[:default]) do
      identity = d.primary || {d.namespace, opm_value(d.namespace, e.object_id)}

      result =
        with {:ok, id} <- field(Identity.validate(identity), "OBJECT_ID") do
          {:ok, id, aliases(e.object_id, id), {:ephemeris, e},
           if(e.has_covariance, do: :history, else: :absent)}
        end

      {fun.(finish(result, name, 0, d), acc), %{"segments" => Ephemeris.report(e)}}
    else
      {:error, %Ccsds.ParseError{} = e} ->
        detail = %{
          "reason" => to_string(e.reason),
          "line" => e.line,
          "segment" => e.segment,
          "field" => e.keyword
        }

        detail =
          if e.keyword == "USEABLE_START_TIME" and e.reason == :epoch_order and
               is_integer(e.segment) and e.segment > 0,
             do:
               Map.merge(detail, %{
                 "previous_segment" => e.segment - 1,
                 "reason" => "overlapping_segments"
               }),
             else: detail

        {fun.(oem_error(name, Map.reject(detail, fn {_, v} -> is_nil(v) end)), acc), %{}}

      {:error, detail} ->
        {fun.(oem_error(name, detail), acc), %{}}
    end
  end

  # Fold directly into the snapshot. A failed document or ambiguous explicit
  # primary discards the tentative accumulator, including its index updates.
  def reduce(name, bytes, d, acc, fun) do
    declaration = %{d | format: :omm}

    emit = fn result, {i, notes, rows} ->
      notes =
        case result do
          {:ok, msg} -> Enum.reduce(msg.deviations, notes, &note(&1, &2, i))
          {:error, _} -> notes
        end

      {i + 1, notes, fun.(record(result, i, name, declaration), rows)}
    end

    initial = {0, %{}, acc}

    decoded =
      case d.format do
        :gp_json -> Ccsds.Odm.GpJson.reduce(bytes, initial, emit)
        :omm -> Ccsds.reduce_omm(bytes, d.options, initial, emit)
      end

    case decoded do
      {:ok, {n, notes, _}} when n != 1 and d.primary != nil ->
        error =
          {:error, %{"level" => "member", "member" => name, "reason" => "ambiguous_primary"}}

        {fun.(error, acc), evidence(n, notes, d.format)}

      {:ok, {n, notes, rows}} ->
        {rows, evidence(n, notes, d.format)}

      {:error, e} ->
        {fun.(failure(name, d, e), acc), evidence(0, %{}, d.format)}
    end
  end

  defp oem_error(name, detail),
    do: {:error, Map.merge(detail, %{"member" => name, "record" => 0, "level" => "record"})}

  defp tle(name, bytes, d) do
    bytes
    |> :binary.split("\n", [:global])
    |> Tle.stream(d.options)
    |> Stream.with_index()
    |> Stream.map(fn
      {{:ok, r}, i} ->
        case finish(gp(r.elements, d, []), name, i, d) do
          {:ok, entry} when r.diagnostics != [] ->
            {:ok, entry, Enum.map(r.diagnostics, &checksum_note(&1, name, i))}

          result ->
            result
        end

      {{:error, e}, i} ->
        {:error,
         %{
           "level" => "record",
           "member" => name,
           "record" => i,
           "line" => e.line,
           "columns" => [e.columns.first, e.columns.last],
           "field" => to_string(e.field),
           "reason" => to_string(e.reason)
         }}
    end)
  end

  defp note(note, acc, i) do
    key = {note.kind, note.keyword}

    case acc do
      %{^key => {n, first, line}} -> Map.put(acc, key, {n + 1, first, line})
      _ -> Map.put(acc, key, {1, i, note.line})
    end
  end

  defp evidence(count, notes, format) do
    deviations =
      for {{kind, key}, {n, i, line}} <- Enum.sort(notes) do
        %{
          "kind" => to_string(kind),
          "keyword" => key,
          "count" => n,
          "first_record" => i,
          "first_line" => line || :null
        }
      end

    data = %{"message_count" => count, "deviations" => deviations}
    if format == :gp_json, do: Map.put(data, "implied", Ccsds.Odm.GpJson.implied()), else: data
  end

  defp record({:error, e}, i, name, _) do
    {:error,
     Map.reject(
       %{
         "level" => "record",
         "member" => name,
         "record" => i,
         "reason" => to_string(e.reason),
         "field" => e.keyword && to_string(e.keyword),
         "line" => e.line
       },
       fn {_, v} -> is_nil(v) end
     )}
  end

  defp record({:ok, %{segments: [seg]}}, i, name, d) do
    result = finish(segment(seg, d), name, i, d)

    object_id = seg.metadata["OBJECT_ID"]

    object_id =
      if d.format in [:omm, :gp_json] and object_id == "UNKNOWN", do: nil, else: object_id

    case {result, object_id} do
      {{:ok, %Entry{aliases: [], id: id} = entry}, value}
      when value not in [nil, ""] and id != {"COSPAR", value} ->
        {:ok, entry,
         [
           %{
             "member" => name,
             "record" => i,
             "reason" => "non_designator_object_id",
             "value" => value
           }
         ]}

      _ ->
        result
    end
  end

  defp failure(name, d, e) do
    detail = %{
      "member" => name,
      "line" => e.line,
      "field" => to_string(e.keyword),
      "reason" => to_string(e.reason)
    }

    # An OPM carries one segment. Semantic errors in its known
    # data fields have a record location even when the codec stops early.
    group = Ccsds.Odm.Fields.group(d.format, e.keyword)

    detail =
      if d.format == :opm and
           group in [
             :metadata,
             :state,
             :mean,
             :tle,
             :covariance,
             :keplerian,
             :spacecraft,
             :maneuver
           ] and
           e.reason in [
             :invalid_unit,
             :missing_keyword,
             :invalid_number,
             :invalid_value,
             :empty_value,
             :invalid_epoch
           ] do
        Map.merge(detail, %{"level" => "record", "record" => 0})
      else
        Map.put(detail, "level", "member")
      end

    {:error, Map.reject(detail, fn {_, v} -> is_nil(v) end)}
  end

  defp checksum_note({:missing_checksum, line}, name, i),
    do: %{"reason" => "missing_checksum", "line" => line, "member" => name, "record" => i}

  defp checksum_note({:checksum_mismatch, line, expected, actual}, name, i),
    do: %{
      "reason" => "checksum_mismatch",
      "line" => line,
      "expected" => expected,
      "actual" => actual,
      "member" => name,
      "record" => i
    }

  defp finish({:ok, id, aliases, {_, data} = orbit, cov}, name, i, d) do
    case Epoch.convert(data.epoch, :tai) do
      {:ok, tai} ->
        {:ok,
         %Entry{
           id: id,
           aliases: aliases,
           orbit: orbit,
           covariance: cov,
           tai_epoch: tai,
           format: d.format,
           member: name,
           record: i
         }}

      {:error, _} ->
        finish({:error, "TIME_SYSTEM", :unconvertible_epoch}, name, i, d)
    end
  end

  defp finish({:error, field, reason}, name, i, _d),
    do:
      {:error,
       %{
         "member" => name,
         "level" => "record",
         "record" => i,
         "field" => field,
         "reason" => to_string(reason)
       }}

  defp segment(s, %{format: :omm} = d) do
    case Sgp4Elements.from_omm(%Ccsds.Omm{segments: [s]}) do
      {:ok, e} -> gp(e, d, s.covariances)
      {:error, {:invalid_field, k}} -> {:error, k, :unsupported_or_invalid}
      {:error, _} -> {:error, "EPOCH", :invalid_epoch}
    end
  end

  defp segment(s, d) do
    m = s.metadata
    v = s.blocks[:state]

    with :ok <- check(m["CENTER_NAME"] == "EARTH", "CENTER_NAME"),
         :ok <- check(is_nil(m["REF_FRAME_EPOCH"]), "REF_FRAME_EPOCH"),
         {:ok, frame} <-
           field(Ccsds.Frame.resolve(m["REF_FRAME"], "EARTH", d.options), "REF_FRAME"),
         :ok <- check(is_map(v), "STATE_VECTOR"),
         {:ok, epoch} <- field(Ccsds.Epoch.to_epoch(v["EPOCH"], m["TIME_SYSTEM"]), "TIME_SYSTEM"),
         {:ok, id} <-
           field(
             Identity.validate(
               d.primary || {d.namespace, opm_value(d.namespace, m["OBJECT_ID"])}
             ),
             "OBJECT_ID"
           ),
         {:ok, cov} <- covariance(s.covariances, m["REF_FRAME"], epoch, false, d.options) do
      state =
        StateVector.new!(
          {v["X"], v["Y"], v["Z"]},
          {v["X_DOT"], v["Y_DOT"], v["Z_DOT"]},
          epoch,
          frame
        )

      {:ok, id, aliases(m["OBJECT_ID"], id), {:state, state}, cov}
    end
  end

  defp opm_value("SATCAT", s) when is_binary(s) do
    case Integer.parse(s) do
      {n, ""} -> n
      _ -> s
    end
  end

  defp opm_value(_, s), do: s

  defp gp(e, d, covs) do
    with {:ok, id} <- gp_id(d, e.catalog_number),
         {:ok, cov} <- covariance(covs, "TEME", e.epoch, true, []) do
      # The fixed-column reader already validated and expanded the TLE designator.
      aliases =
        if d.format == :tle and e.international_designator do
          [{"COSPAR", e.international_designator}]
        else
          aliases(e.international_designator, id)
        end

      {:ok, id, aliases, {:sgp4, e}, cov}
    end
  end

  defp gp_id(%{primary: id}, _) when not is_nil(id), do: {:ok, id}
  defp gp_id(%{namespace: "SATCAT"}, n), do: {:ok, {"SATCAT", n}}
  defp gp_id(%{namespace: "COSPAR"}, _), do: {:error, "NORAD_CAT_ID", :invalid_designator}
  defp gp_id(%{namespace: ns}, n), do: {:ok, {ns, Integer.to_string(n)}}

  defp aliases(s, _) when s in [nil, ""], do: []

  defp aliases(s, id) do
    case Identity.validate({"COSPAR", s}) do
      {:ok, a} when a != id -> [a]
      _ -> []
    end
  end

  defp covariance([], _, _, _, _), do: {:ok, :absent}

  defp covariance([c], source_frame, epoch, mean?, opts) do
    frame = c.cov_ref_frame || source_frame

    with :ok <-
           check(
             frame in ["RTN", "RSW", "RIC"] or
               match?({:ok, _}, Ccsds.Frame.resolve(frame, "EARTH", opts)),
             "COV_REF_FRAME"
           ),
         {:ok, evidence} <- field(Covariance.from_packed(c), "COVARIANCE_MATRIX") do
      {:ok,
       {:supplied,
        %{
          matrix: evidence.matrix,
          units: evidence.unit_contract,
          frame: frame,
          epoch: epoch,
          attached_to_mean_elements: mean?,
          propagated: false
        }}}
    end
  end

  defp covariance(_, _, _, _, _), do: {:error, "COVARIANCE_MATRIX", :multiple_covariances}
  defp field({:ok, _} = ok, _), do: ok
  defp field({:error, {:invalid_field, k}}, _), do: {:error, k, :invalid_field}
  defp field({:error, {reason, _}}, key), do: {:error, key, reason}
  defp field({:error, reason}, key), do: {:error, key, reason}
  defp check(true, _), do: :ok
  defp check(false, k), do: {:error, k, :unsupported_or_invalid}
end
