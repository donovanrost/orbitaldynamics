defmodule Orbital.ReplanningEvidence.PressureSupport do
  @moduledoc """
  The shared parts of the per-family pressure event and branch builders: the single-event derived
  branch every `*PressureEvents` module wraps its event in, the sources-to-branches loop, and the
  row helpers (`put_if_present/3`, `put_operator_review_row_fallback/4`,
  `operator_review_trust_boundary/1`, `feedback_event_trust_boundary/3`, `low_feedback_factor?/2`)
  that the builders used to repeat, and the shared tails of the feedback events:
  `operational_feedback_event/4` (events derived from operational-feedback overrides) and
  `review_feedback_tail/4` (events derived from review rows).

  A family's builder module keeps what is its own (which rows press, the event fields, the branch
  identity) and calls this module for the rest. Conversion is per module and whole: a module either
  declares its branch with `event_branch/4` or keeps its own bespoke branch builder.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.CampaignEvidence.Feedback.TrustBoundaries
  alias Orbital.ReplanningEvidence.ObservationQualityValues

  @doc """
  The derived branch of one pressure event: `[]` for `nil`, else a one-event branch whose id and
  label are `id_prefix`/`label_prefix` followed by the identity (`identity` is called only for an
  event, since the identity of a row without pressure may be meaningless).
  """
  @spec event_branch(map() | nil, {String.t(), String.t()}, String.t(), (-> term())) :: [map()]
  def event_branch(nil, _prefixes, _source_path, _identity), do: []

  def event_branch(event, {id_prefix, label_prefix}, source_path, identity) do
    identity = identity.()

    [
      %{
        "id" => id_prefix <> to_string(identity),
        "label" => label_prefix <> to_string(identity),
        "events" => [event],
        "metadata" => %{"derived_source" => source_path}
      }
    ]
  end

  @doc """
  The branches of the `{row, source_path, index}` pressure rows a family's source-report reader
  `rows_fun` returns for `sources`, through the family's `branch_fun` (`pressure_branch/3`).
  """
  @spec branches_from_sources(term(), (term() -> [tuple()]), (map(), String.t(), term() ->
                                                                [map()])) ::
          [map()]
  def branches_from_sources(sources, rows_fun, branch_fun) do
    sources
    |> rows_fun.()
    |> Enum.flat_map(fn {row, source_path, index} -> branch_fun.(row, source_path, index) end)
  end

  @doc "The trust boundary of an operator-review row, else of its provenance or source report."
  @spec operator_review_trust_boundary(map()) :: term()
  def operator_review_trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  @doc "`source[field]` when set, else `row[row_field || field]` when that is present."
  @spec put_operator_review_row_fallback(map(), map(), String.t(), String.t() | nil) :: map()
  def put_operator_review_row_fallback(source, row, field, row_field) do
    row_field = row_field || field

    case Map.get(source, field) do
      value when value in [nil, ""] -> put_if_present(source, field, row[row_field])
      _value -> source
    end
  end

  @doc """
  `source` with each of `fields` filled from `row` when `source` lacks it
  (`put_operator_review_row_fallback/4`); an entry is a field name or a `{field, row_field}` pair
  that reads a differently named row field.
  """
  @spec put_row_fallbacks(map(), map(), [String.t() | {String.t(), String.t()}]) :: map()
  def put_row_fallbacks(source, row, fields) do
    Enum.reduce(fields, source, fn
      {field, row_field}, acc -> put_operator_review_row_fallback(acc, row, field, row_field)
      field, acc -> put_operator_review_row_fallback(acc, row, field, nil)
    end)
  end

  @doc "Puts `key` unless the value is `nil` or the empty string."
  @spec put_if_present(map(), term(), term()) :: map()
  def put_if_present(map, _key, value) when value in [nil, ""], do: map
  def put_if_present(map, key, value), do: Map.put(map, key, value)

  @doc "The event trust boundary of a feedback row (see `TrustBoundaries.event_boundary/3`)."
  @spec feedback_event_trust_boundary(term(), term(), term()) :: term()
  def feedback_event_trust_boundary(trust_boundary, field, key) do
    TrustBoundaries.event_boundary(trust_boundary, field, key)
  end

  @doc "Whether `factor` is a number below the numeric `threshold`."
  @spec low_feedback_factor?(term(), term()) :: boolean()
  def low_feedback_factor?(factor, threshold) when is_number(factor) and is_number(threshold),
    do: factor < threshold

  def low_feedback_factor?(_factor, _threshold), do: false

  @feedback_weight_fields [
    "feedback_weight",
    "feedback_weight_source",
    "feedback_sample_weight",
    "feedback_sample_weight_source",
    "sample_weight",
    "sample_weight_source",
    "confidence_weight",
    "confidence_weight_source"
  ]

  @doc "Puts the feedback weight fields `source` carries onto `event`."
  @spec put_feedback_weight_fields(map(), map()) :: map()
  def put_feedback_weight_fields(event, source) do
    Enum.reduce(@feedback_weight_fields, event, fn field, acc ->
      put_if_present(acc, field, source[field])
    end)
  end

  @doc "Puts the observation image-quality fields of `source` onto `event`."
  @spec put_observation_quality_feedback_fields(map(), map()) :: map()
  def put_observation_quality_feedback_fields(event, source) do
    event
    |> put_if_present("image_quality_score", ObservationQualityValues.image_quality_score(source))
    |> put_if_present(
      "image_quality_status",
      ObservationQualityValues.image_quality_status(source)
    )
    |> put_if_present(
      "image_quality_source",
      ObservationQualityValues.image_quality_source(source)
    )
    |> put_if_present(
      "cloud_cover_fraction",
      ObservationQualityValues.cloud_cover_fraction(source)
    )
    |> put_if_present("blur_score", ObservationQualityValues.blur_score(source))
  end

  @doc """
  An event derived from the operational-feedback override `field` (for example
  `"station_throughput_factor"`): `fields` plus the event `type`, the `operational_feedback.<field>`
  source, the zero-to-horizon window and the trust boundary the feedback provenance assigns to
  `field` and `ctx.key` (`"default"` when the key is `nil`), with `nil` values dropped.

  `ctx` carries `:scope` (the `"feedback_scope"`), `:key`, `:horizon_end_s` and `:trust_boundary`.
  """
  @spec operational_feedback_event(String.t(), String.t(), map(), map()) :: map()
  def operational_feedback_event(type, field, fields, ctx) do
    Map.merge(fields, %{
      "type" => type,
      "feedback_source" => "operational_feedback." <> field,
      "feedback_scope" => ctx.scope,
      "starts_at_s" => 0.0,
      "ends_at_s" => ctx.horizon_end_s,
      "trust_boundary" =>
        feedback_event_trust_boundary(ctx.trust_boundary, field, ctx.key || "default")
    })
    |> Encoding.compact_map()
  end

  @doc """
  The tail fields of an event derived from the review `row`: `"feedback_source"` (`source_path`),
  `"feedback_scope"` (`scope`) and the row's operator-review trust boundary, plus
  `"derivation_reasons"` and `"feedback_key"` when `opts` give `:reasons` and `:key` (a key that is
  given but `nil` stays in the map, so callers compact when the event is compacted).
  """
  @spec review_feedback_tail(map(), String.t() | nil, String.t(), keyword()) :: map()
  def review_feedback_tail(row, source_path, scope, opts \\ []) do
    %{
      "feedback_source" => source_path,
      "feedback_scope" => scope,
      "trust_boundary" => operator_review_trust_boundary(row)
    }
    |> put_opt(opts, :reasons, "derivation_reasons")
    |> put_opt(opts, :key, "feedback_key")
  end

  defp put_opt(map, opts, opt, field) do
    case Keyword.fetch(opts, opt) do
      {:ok, value} -> Map.put(map, field, value)
      :error -> map
    end
  end
end
