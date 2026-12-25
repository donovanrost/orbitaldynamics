defmodule Orbital.Astro.Environment.CachedEnvironment do
  @moduledoc """
  Sample provider over the source-bound JPL/IERS environment dataset, with an epoch cache.

  This adapter is explicitly Earth/J2000/UTC and inherits the dataset's finite
  coverage and Bulletin B Earth orientation. No UTC/TDB conversion is performed.

  `with_epoch_cache/2` memoises `at/2` per epoch (bounded) for one dataset while a
  caller-supplied function runs. It prepares the source-bound sampler on the first
  cache miss and keeps it when old epochs are evicted. Use `Orbital.Astro.Environment.Provider.with_epoch_cache/2`
  to reach it from engine code without naming this module.
  """
  @behaviour Orbital.Astro.Environment.Provider

  @impl true
  def id, do: "cached_environment"
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Astro.Environment.SourceBoundProvider, as: Provider
  alias Orbital.Astro.Environment.SourceBoundProvider.Dataset

  # Conservative bound for the four-day pinned campaign (ERA dominates at 7.293e-5 rad/s).
  def angular_speed_bound, do: 7.4e-5

  @impl true
  def sun_direction_rate_bound(%Dataset{} = dataset, {a, b}) do
    if a <= b and a >= dataset.coverage["starts_at_s"] and b <= dataset.coverage["ends_at_s"] do
      dataset.samples
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.filter(fn [p, q] -> p.seconds_since_j2000 <= b and q.seconds_since_j2000 >= a end)
      |> Enum.reduce_while({:ok, 0.0}, fn [p, q], {:ok, bound} ->
        # Normalizing a linear position gives angular speed at most |p'| / |p|.
        # Every point on this chord is within its length of either endpoint.
        alias Orbital.Foundation.Vector3, as: V
        chord = V.norm(V.subtract(q.sun_position_km, p.sun_position_km))
        radius = max(V.norm(p.sun_position_km), V.norm(q.sun_position_km)) - chord

        if radius > 0,
          do:
            {:cont,
             {:ok, max(bound, chord / ((q.seconds_since_j2000 - p.seconds_since_j2000) * radius))}},
          else: {:halt, :unknown}
      end)
    else
      :unknown
    end
  end

  @cache_key {__MODULE__, :epochs}
  @max_epochs 4096

  @impl true
  def with_epoch_cache(
        %{environment_provider: __MODULE__, environment_config: %Dataset{} = dataset},
        run
      ) do
    previous = Process.put(@cache_key, {dataset, nil, %{}})

    try do
      run.()
    after
      if previous == nil, do: Process.delete(@cache_key), else: Process.put(@cache_key, previous)
    end
  end

  def with_epoch_cache(_context, run), do: run.()

  # This guarantee applies only to the digest-validated campaign table. All
  # four Sun vectors have negative y, Bulletin B covers the same UTC days with
  # constant TAI-UTC and |DUT1| < 0.08 s, and the prepared TT pole table spans
  # both endpoints (|X|, |Y| < 0.003). Revisit these bounds if the table changes.
  @impl true
  def covers_span?(
        %{
          time_scale: :utc,
          frame: frame,
          environment_config:
            %Dataset{
              body: "earth",
              time_scale: "utc",
              coverage: %{"starts_at_s" => first, "ends_at_s" => last}
            } = dataset
        },
        a,
        b
      )
      when is_number(a) and is_number(b) and first <= a and a <= b and b <= last do
    Frame.compatible?(frame, Frame.earth_inertial_j2000()) and
      match?({:ok, _}, Provider.timeline(dataset))
  end

  def covers_span?(_, _, _), do: false

  @impl true
  def deterministic?(%Dataset{}), do: true
  def deterministic?(_config), do: false

  @impl true
  def at(%Epoch{scale: :utc} = epoch, %Dataset{body: "earth", time_scale: "utc"} = dataset) do
    case Process.get(@cache_key) do
      {^dataset, sampler, epochs} ->
        case Map.fetch(epochs, epoch) do
          {:ok, environment} ->
            {:ok, environment}

          :error ->
            with {:ok, sampler} <- prepared_sampler(sampler, dataset),
                 {:ok, environment} <- environment_at(epoch, sampler) do
              epochs = if map_size(epochs) >= @max_epochs, do: %{}, else: epochs
              Process.put(@cache_key, {dataset, sampler, Map.put(epochs, epoch, environment)})
              {:ok, environment}
            end
        end

      _ ->
        with {:ok, sampler} <- Provider.prepare_epoch_sampler(dataset) do
          environment_at(epoch, sampler)
        end
    end
  end

  def at(_epoch, _dataset), do: {:error, :campaign_environment_requires_earth_j2000_utc}

  # Keep a single complete record when the caller shares an epoch cache.
  @impl true
  def geometry_at(
        %Epoch{scale: :utc} = epoch,
        %Dataset{body: "earth", time_scale: "utc"} = dataset
      ) do
    case Process.get(@cache_key) do
      {^dataset, _, _} ->
        at(epoch, dataset)

      _ ->
        with {:ok, sampler} <- Provider.prepare_epoch_sampler(dataset, :position),
             do: environment_at(epoch, sampler)
    end
  end

  def geometry_at(epoch, dataset), do: at(epoch, dataset)

  defp prepared_sampler(nil, dataset), do: Provider.prepare_epoch_sampler(dataset)
  defp prepared_sampler(sampler, _dataset), do: {:ok, sampler}

  defp environment_at(epoch, sampler) do
    with {:ok, direction, position, rate, acceleration, r} <- sampler.(epoch) do
      {:ok,
       %{
         frame: Frame.earth_inertial_j2000(),
         epoch: epoch,
         sun_direction: direction,
         sun_direction_rate: rate,
         sun_direction_acceleration: acceleration,
         sun_position_km: position,
         fixed_spin: r.omega,
         to_fixed: Orbital.Astro.EarthOrientation.Matrix.multiply(r.from_tirs, r.to_tirs)
       }}
    end
  end

  @impl true
  def sun_range_bounds(%Dataset{samples: samples}) do
    # The norm on a linear chord is bounded above by its larger endpoint.
    # Triangle inequality supplies a conservative lower bound throughout it.
    alias Orbital.Foundation.Vector3, as: V

    samples
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.reduce(nil, fn [a, b], bounds ->
      peak = max(V.norm(a.sun_position_km), V.norm(b.sun_position_km))
      lower = peak - V.norm(V.subtract(a.sun_position_km, b.sun_position_km))

      case bounds do
        nil -> {lower, peak}
        {lo, hi} -> {min(lo, lower), max(hi, peak)}
      end
    end)
  end

  @impl true
  def describe(%Dataset{} = dataset) do
    %{
      "model" => "source_bound_campaign_environment",
      "table_id" => dataset.table_id,
      "provider_revision" => dataset.provider_revision,
      "dataset_revision" => dataset.dataset_revision,
      "coverage" => dataset.coverage,
      "sources" => dataset.sources,
      "known_limits" => dataset.known_limits,
      "content_verification" => dataset.content_verification
    }
  end
end
