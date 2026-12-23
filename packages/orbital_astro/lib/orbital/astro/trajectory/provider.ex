defmodule Orbital.Astro.Trajectory.Provider do
  @moduledoc """
  Ordered source evaluation for a mission grid. External applications register
  `{kind, module}` pairs under `:trajectory_providers`. The caller supplies the
  exact UTC origin, duration, spacing, optional initial scenario and environment.
  Implementations return source-frame states in km and km/s at the requested offsets.
  """
  alias Orbital.Astro.{Scenario, Environment.EphemerisTime}
  alias Orbital.Astro.Trajectory.{Rows, Hermite}
  alias Orbital.Foundation.{Epoch, Frame, Vector3, Arguments}
  alias Orbital.Artifact.Encoding
  alias Orbital.Astro.{FrameTransform, Environment.Ephemeris}

  @enforce_keys [:first, :rows, :reconstruction, :assumptions]
  defstruct @enforce_keys

  @callback initial_state?() :: boolean()
  @callback evaluate(map(), map(), [number()]) ::
              {:ok, [Orbital.Foundation.StateVector.t()], map()} | {:error, term()}

  defmodule Error do
    defexception [:reason]
    def message(e), do: "trajectory provider: #{inspect(e.reason)}"
  end

  def reject!(reason), do: raise(Error, reason: reason)
  def require_ok!({:ok, v}), do: v
  def require_ok!({:error, reason}), do: reject!(reason)

  def fields!(spec, allowed) do
    if Map.keys(spec) -- allowed != [], do: reject!(:unknown_provider_field)
  end

  def resolve!(%{"kind" => "j2"} = spec) when map_size(spec) == 1, do: :j2

  def resolve!(%{"kind" => kind} = spec) when is_binary(kind) do
    if Map.has_key?(spec, "maneuvers") or Map.has_key?(spec, "burns"),
      do: reject!(:unsupported_maneuvers)

    case Map.get(spec, "origin", "earth") do
      "earth" -> :ok
      "moon" when kind in ["numerical", "ephemeris"] -> :ok
      _ -> reject!(:unsupported_origin)
    end

    if Map.get(spec, "time_scale", "utc") != "utc", do: reject!(:unsupported_time_scale)

    entries =
      for {app, _, _} <- Application.loaded_applications(),
          {^kind, module} <- Application.get_env(app, :trajectory_providers, []),
          do: module

    case {kind, entries} do
      {"numerical", []} -> Orbital.Astro.Trajectory.Numerical
      {"j2", _} -> reject!(:invalid_j2)
      {_, [module]} when kind != "numerical" -> module
      _ -> reject!({:unknown_or_ambiguous_provider, kind})
    end
  end

  def resolve!(_), do: reject!(:invalid_provider)

  @doc "Prepare immutable elapsed-time rows with their reconstruction and planning evidence."
  def prepare!(spec, ctx), do: prepare!(resolve!(spec), spec, ctx)

  @doc false
  def prepare!(:j2, _, ctx), do: zonal!(ctx.scenario, Map.get(ctx, :max_step, ctx.step), nil)
  def prepare!(module, spec, ctx), do: cubic!(module, spec, ctx)

  @doc false
  def zonal!(scenario, step, prepared) do
    alias Orbital.Astro.Propagators.J2
    first = scenario.initial_state

    {rows, assumptions} =
      if prepared do
        {prepared, J2.assumptions(scenario, step, nil)}
      else
        {:ok, rows, assumptions} =
          J2.propagate_into(scenario, [max_step_s: step], fn states ->
            for state <- states,
                into: <<>>,
                do: Rows.pack(state, Epoch.diff(state.epoch, first.epoch))
          end)

        {rows, assumptions}
      end

    %__MODULE__{rows: rows, first: first, reconstruction: :zonal, assumptions: assumptions}
  end

  @doc "Materialize a prepared grid. Fleet readers can instead use the packed rows directly."
  def states(%__MODULE__{rows: rows, first: first}) do
    for i <- 0..(div(byte_size(rows), Rows.row_bytes()) - 1), do: Rows.at(rows, i, first)
  end

  defp cubic!(module, spec, ctx) do
    %{epoch: epoch, duration: duration, step: step} = ctx

    unless Arguments.finite_number?(step) and step > 0 and Arguments.finite_number?(duration) and
             duration > 0,
           do: reject!(:invalid_trajectory_grid)

    if epoch.scale != :utc, do: reject!(:unsupported_time_scale)
    start = Epoch.to_seconds(epoch)

    case EphemerisTime.continuous_span(:utc, start, start + duration) do
      :ok -> :ok
      {:error, reason} -> reject!(reason)
    end

    count = Rows.count(duration, step)

    if 4 * (count - 1) + 1 > Orbital.Astro.Propagators.Numerical.limits().output_epochs,
      do: reject!(:check_grid_too_large)

    p = tolerance!(spec, "position_tolerance_m", 1.0)
    v = tolerance!(spec, "velocity_tolerance_m_s", 0.1)
    grid = Scenario.sample_times(duration, step)

    offsets =
      for [a, b] <- Enum.chunk_every(grid, 2, 1, :discard), i <- 0..3, do: a + (b - a) * i / 4

    times = offsets ++ [duration * 1.0]

    params =
      Map.drop(spec, ~w(kind origin time_scale position_tolerance_m velocity_tolerance_m_s))

    {params, ctx} = source_context(spec, params, ctx)

    {states, descriptor} =
      case module.evaluate(params, ctx, times) do
        {:ok, states, descriptor} -> {states, descriptor}
        {:error, reason} -> reject!(reason)
      end

    {states, descriptor} = grid_states(states, descriptor, ctx)
    frame = Frame.earth_inertial_j2000()

    if length(states) != length(times) or
         not Enum.zip_reduce(states, times, true, fn s, t, valid ->
           valid and s.frame == frame and s.epoch == Epoch.add(epoch, t)
         end),
       do: reject!(:invalid_source_grid)

    {pe, ve, acc} =
      states |> Enum.chunk_every(5, 4, :discard) |> Enum.reduce({0.0, 0.0, 0.0}, &check/2)

    if pe > p or ve > v, do: reject!({:reconstruction_tolerance_exceeded, pe, ve})
    anchors = Enum.take_every(states, 4)
    rows = Enum.zip_with(anchors, grid, &Rows.pack/2) |> IO.iodata_to_binary()

    evidence = %{
      "kind" => spec["kind"],
      "version" => 1,
      "parameters" => descriptor,
      "recipe_sha256" => Encoding.content_digest(spec),
      "rows_sha256" => Encoding.sha256_hex(rows),
      "origin" => "earth",
      "frame" => "eci_j2000",
      "time_scale" => "utc",
      "epoch_s" => start,
      "duration_s" => duration,
      "anchor_step_s" => step,
      "anchor_count" => count,
      "reconstruction" => "cubic_hermite_pv",
      "position_tolerance_m" => p,
      "velocity_tolerance_m_s" => v,
      "max_position_residual_m" => pe,
      "max_velocity_residual_m_s" => ve,
      "acceleration_bound_km_s2" => acc
    }

    %__MODULE__{
      first: hd(anchors),
      rows: rows,
      reconstruction: {:cubic, acc},
      assumptions: %{"trajectory_provider" => evidence}
    }
  end

  # Read the kernel once. Numerical perturbations and the translation to
  # the shared grid must use exactly the same ephemeris.
  defp source_context(%{"origin" => "moon", "kind" => kind}, params, ctx) do
    {bytes, params} =
      case {kind, params} do
        {"numerical", %{"third_body" => %{"spk_base64" => bytes}}} -> {bytes, params}
        {"ephemeris", %{"spk_base64" => _}} -> Map.pop(params, "spk_base64")
        _ -> reject!(:missing_translation_spk)
      end

    kernel = load_spk!(bytes)
    {params, Map.merge(ctx, %{source_center: :moon, source_kernel: kernel})}
  end

  defp source_context(_, params, ctx), do: {params, Map.put(ctx, :source_center, :earth)}

  @doc false
  def load_spk!(bytes) when is_binary(bytes) do
    case Base.decode64(bytes) do
      {:ok, data} -> require_ok!(Ephemeris.load({:binary, data}))
      _ -> reject!(:invalid_spk)
    end
  end

  def load_spk!(_), do: reject!(:invalid_spk)

  defp grid_states(states, d, %{source_center: :earth}), do: {states, d}

  defp grid_states([first | _] = states, d, %{source_kernel: k} = ctx) do
    span = {ctx.epoch, Epoch.add(ctx.epoch, ctx.duration)}
    context = require_ok!(FrameTransform.Context.prepare(k, [moon: :earth], span))
    source = first.frame
    unless source in [Frame.moon_icrf(), Frame.moon_eme2000()], do: reject!(:unsupported_origin)
    dst = Frame.earth_inertial_j2000()

    converted =
      for s <- states do
        unless s.frame == source, do: reject!(:invalid_source_grid)
        transform = require_ok!(FrameTransform.prepare(source, dst, s.epoch, context))
        {r, v} = FrameTransform.apply(transform, s.position_km, s.velocity_km_s)
        %{s | frame: dst, position_km: r, velocity_km_s: v}
      end

    {converted,
     Map.merge(d, %{
       "source_center" => "moon",
       "source_frame" => Atom.to_string(source.name),
       "translation_spk_sha256" => k.sha256
     })}
  end

  defp grid_states(_, _, _), do: reject!(:invalid_source_grid)

  defp tolerance!(spec, key, default) do
    x = Map.get(spec, key, default)
    unless Arguments.finite_number?(x) and x > 0, do: reject!({:invalid_tolerance, key})
    x
  end

  defp check([a, q, m, r, b], {p, v, acc}) do
    t = Epoch.to_seconds(a.epoch)
    h = Epoch.to_seconds(b.epoch) - t
    if h <= 0, do: reject!(:collapsed_grid)
    bound = max(acc, Hermite.acceleration_bound(a, b, h))

    Enum.reduce([q, m, r], {p, v, bound}, fn direct, {p, v, bound} ->
      s = Hermite.sample(a, b, Epoch.to_seconds(direct.epoch) - t, h, direct.epoch)

      {max(p, error(s.position_km, direct.position_km)),
       max(v, error(s.velocity_km_s, direct.velocity_km_s)), bound}
    end)
  end

  defp error(a, b), do: Vector3.norm(Vector3.subtract(a, b)) * 1000
end
