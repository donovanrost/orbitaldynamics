defmodule Orbital.OrbitData.Catalog.Reader do
  @moduledoc false
  alias Orbital.Ccsds
  alias Orbital.Foundation.{Epoch, StateVector}
  alias Orbital.OrbitData.{Covariance, Sgp4Elements, Tle}
  alias Orbital.OrbitData.Catalog.{Entry, Identity}

  def declaration(%{format: fmt} = d) when fmt in [:tle, :omm, :opm] do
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

  defp options(:opm, [convention: :iau_2006_2000a] = opts), do: {:ok, opts}
  defp options(_, []), do: {:ok, []}
  defp options(_, _), do: :error

  def json(d),
    do:
      %{
        "format" => Atom.to_string(d.format),
        "namespace" => d.namespace,
        "primary" => d.primary && Identity.json(d.primary),
        "options" => Map.new(d.options, fn {k, v} -> {Atom.to_string(k), Atom.to_string(v)} end)
      }
      |> Map.reject(fn {_, v} -> is_nil(v) end)

  def records(name, bytes, %{format: :tle} = d) do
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

  def records(name, bytes, d) do
    codec = if d.format == :omm, do: Ccsds.Omm, else: Ccsds.Opm

    case if(String.valid?(bytes),
           do: codec.decode(bytes),
           else: {:error, %Ccsds.ParseError{reason: :invalid_encoding}}
         ) do
      {:ok, %{segments: segments}} when length(segments) != 1 and d.primary != nil ->
        [{:error, %{"level" => "member", "member" => name, "reason" => "ambiguous_primary"}}]

      {:ok, %{segments: segments}} ->
        segments
        |> Stream.with_index()
        |> Stream.map(fn {s, i} -> finish(segment(s, d), name, i, d) end)

      {:error, e} ->
        detail = %{
          "member" => name,
          "line" => e.line,
          "field" => to_string(e.keyword),
          "reason" => to_string(e.reason)
        }

        # An OPM or OMM carries one segment. Semantic errors in its known
        # data fields have a record location even when the codec stops early.
        group = Ccsds.Odm.Fields.group(d.format, e.keyword)

        detail =
          if group in [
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

        [{:error, Map.reject(detail, fn {_, v} -> is_nil(v) end)}]
    end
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
           epoch: data.epoch,
           tai_s: tai.seconds_since_j2000,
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

      aliases =
        case Identity.validate({"COSPAR", m["OBJECT_ID"]}) do
          {:ok, alias_id} when alias_id != id -> [alias_id]
          _ -> []
        end

      {:ok, id, aliases, {:state, state}, cov}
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
    value =
      if d.namespace == "SATCAT", do: e.catalog_number, else: Integer.to_string(e.catalog_number)

    with {:ok, id} <- field(Identity.validate(d.primary || {d.namespace, value}), "NORAD_CAT_ID"),
         {:ok, aliases} <- aliases(e.international_designator, id),
         {:ok, cov} <- covariance(covs, "TEME", e.epoch, true, []),
         do: {:ok, id, aliases, {:sgp4, e}, cov}
  end

  defp aliases(s, _) when s in [nil, ""], do: {:ok, []}

  defp aliases(s, id) do
    with {:ok, a} <- field(Identity.validate({"COSPAR", s}), "OBJECT_ID"),
         do: {:ok, if(a == id, do: [], else: [a])}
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
