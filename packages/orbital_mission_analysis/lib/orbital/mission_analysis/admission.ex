defmodule Orbital.MissionAnalysis.Admission do
  @moduledoc """
  Resource envelope for compact indexed discovery. Supply this struct as
  `:admission` with a discovery sink. Grid credits count certified candidate
  samples. Mission and per-spacecraft ceilings apply independently. Workers
  share a pool of `workers * prefetch_batches` result grants. The default
  depth is two. Each batch must fit its individual result byte credit.

  Result, retained, callback and assembled-report charges use uncompressed Erlang
  external term bytes. A final report writer charges the actual delivered bytes,
  including framing and any compression. The retained limit covers resident opportunity
  data. Shared-demand routing reads one asset at a time and keeps proposals for
  physical evaluation. Their charge remains reserved through publication.
  When discovery and routing overlap, a reader waits for final metadata
  if a conservative bound on their combined payload cannot prove a charge
  fits. Only the exact sequential charge can reject a run. Discovery errors
  still take precedence over scheduling errors.
  Schedulers that require every row charge the full set.
  The two disk limits count trajectory writes (`spool_bytes`) and framed
  opportunity partitions (`opportunity_spool_bytes`) independently. A spool rejection reports its first disallowed byte
  offset. Replay counts uncached planning callbacks, including failed trials.
  A coordinator can retain its allowance plus up to `workers * prefetch_batches * result_bytes`
  in outstanding result payloads. The output limit applies independently to
  cumulative evidence callbacks and final report publication.
  Runtime metadata and working heaps are outside these ETF payload counts.
  """
  @legacy_grid 3_000_000
  @legacy_max 100_000_000
  @integer_limit 0x7FFF_FFFF_FFFF_FFFF
  @enforce_keys [
    :workers,
    :batch_work,
    :result_bytes,
    :retained_bytes,
    :spool_bytes,
    :opportunity_spool_bytes,
    :output_bytes,
    :replay_evaluations
  ]
  defstruct @enforce_keys ++ [mission_work: nil, spacecraft_work: nil, prefetch_batches: 2]

  @type t :: %__MODULE__{
          workers: 1..64,
          prefetch_batches: 1..64,
          mission_work: pos_integer() | nil,
          spacecraft_work: pos_integer() | nil,
          batch_work: pos_integer(),
          result_bytes: pos_integer(),
          retained_bytes: pos_integer(),
          spool_bytes: pos_integer(),
          opportunity_spool_bytes: pos_integer(),
          output_bytes: pos_integer(),
          replay_evaluations: pos_integer()
        }

  defmodule Rejection do
    @moduledoc "Resource, owner, attempted charge and limit of a rejected operation."
    defexception [:budget, :scope, :unit, :required, :limit, :stage, :hint]

    def message(r),
      do:
        "#{r.budget} at #{inspect(r.scope)} requires #{r.required} #{r.unit}, limit #{r.limit}. #{r.hint}"
  end

  def legacy_grid, do: @legacy_grid
  def legacy_max, do: @legacy_max
  def integer_limit, do: @integer_limit

  @doc "Decodes a JSON object with the public budget field names."
  def from_map!(fields) when is_map(fields) do
    keys =
      Map.new(
        @enforce_keys ++ [:mission_work, :spacecraft_work, :prefetch_batches],
        &{Atom.to_string(&1), &1}
      )

    values =
      Map.new(fields, fn {k, v} ->
        key = keys[k] || raise ArgumentError, "unknown admission field #{inspect(k)}"
        {key, v}
      end)

    struct!(__MODULE__, values) |> validate!()
  end

  def validate!(%__MODULE__{} = b) do
    unless is_integer(b.workers) and b.workers in 1..64 and
             is_integer(b.prefetch_batches) and b.prefetch_batches in 1..64 and
             (b.mission_work != nil or b.spacecraft_work != nil) and
             Enum.all?(Map.from_struct(b), fn
               {k, nil} when k in [:mission_work, :spacecraft_work] -> true
               {_, n} -> is_integer(n) and n in 1..@integer_limit
             end),
           do: raise(ArgumentError, "invalid compact admission envelope")

    b
  end

  def validate!(_), do: raise(ArgumentError, "admission requires an Admission struct")

  def legacy(limit, workers, batch) do
    {mission, spacecraft} =
      case limit do
        {:per_spacecraft, n} -> {nil, n}
        n -> {n, nil}
      end

    %__MODULE__{
      workers: workers,
      batch_work: batch,
      mission_work: mission,
      spacecraft_work: spacecraft,
      result_bytes: nil,
      retained_bytes: nil,
      spool_bytes: nil,
      opportunity_spool_bytes: nil,
      output_bytes: nil,
      replay_evaluations: nil
    }
  end

  def check!(_budget, _scope, _unit, _required, nil, _stage), do: :ok
  def check!(_budget, _scope, _unit, required, limit, _stage) when required <= limit, do: :ok

  def check!(budget, scope, unit, required, limit, stage) do
    raise Rejection,
      budget: budget,
      scope: scope,
      unit: unit,
      required: required,
      limit: limit,
      stage: stage,
      hint: "Increase #{budget} or reduce the input at this scope."
  end

  def supported!(true), do: :ok

  def supported!(_) do
    raise Rejection,
      budget: :unsupported_model,
      scope: :structural,
      unit: :models,
      required: 1,
      limit: 0,
      stage: :preflight,
      hint:
        "Use compact indexed discovery with a projectable reference sampler and a discovery sink."
  end

  @doc false
  def with_output(nil, opts, fun), do: fun.(opts)

  def with_output(budget, opts, fun) do
    delivered = :atomics.new(1, [])

    opts =
      Enum.reduce([:discovery_sink, :verification_sink], opts, fn key, acc ->
        case acc[key] do
          sink when is_function(sink, 1) ->
            Keyword.put(acc, key, fn payload ->
              bytes = :erlang.external_size(payload)

              if key == :discovery_sink do
                check!(
                  :result_bytes,
                  {:batch, payload["asset_id"], 0},
                  :bytes,
                  bytes,
                  budget.result_bytes,
                  :discovery
                )
              end

              total = :atomics.add_get(delivered, 1, bytes)
              check!(:output_bytes, :mission, :bytes, total, budget.output_bytes, :output)
              sink.(payload)
            end)

          _ ->
            acc
        end
      end)

    case fun.(opts) do
      {:ok, report, timings} ->
        {us, bytes} =
          if opts[:report_sink],
            do: {0, timings["published_report_bytes"]},
            else: :timer.tc(fn -> check_output!(budget, report) end)

        {:ok, report,
         Map.merge(timings, %{
           "sink_output_bytes" => :atomics.get(delivered, 1),
           "report_output_bytes" => bytes,
           "report_size_ms" => us / 1000
         })}

      error ->
        error
    end
  end

  def check_output!(nil, _), do: 0

  def check_output!(budget, term) do
    bytes = :erlang.external_size(term)
    check!(:output_bytes, :mission, :bytes, bytes, budget.output_bytes, :output)
    bytes
  end
end
