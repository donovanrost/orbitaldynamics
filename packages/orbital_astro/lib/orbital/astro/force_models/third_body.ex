defmodule Orbital.Astro.ForceModels.ThirdBody do
  @moduledoc """
  Differential Newtonian gravity for an ordered list of geometric ephemerides.
  Configure each body as `{positions, gm_km3_s2, source_label}`, using a shared
  EME2000 ephemeris position handle or an `AnalyticSun` struct. The observer must be
  the scenario centre. No light-time or aberration correction is applied.
  """
  @behaviour Orbital.Astro.ForceModels.Force
  alias Orbital.Astro.Environment.{AnalyticSun, Ephemeris, EphemerisTime, StagePositions}
  alias Orbital.Astro.ForceModels.ThirdBody.Kernel
  alias Orbital.Foundation.{Arguments, Vector3, LeapSeconds}

  @impl true
  def prepare([_ | _] = bodies, %{
        central_body: %{name: center},
        initial_state: %{frame: %{orientation: :j2000, center: center}, epoch: epoch},
        duration_s: duration
      }) do
    with true <- Enum.all?(bodies, &valid_body?(&1, center)),
         ids = Enum.map(bodies, fn {p, _, _} -> p.target end),
         true <- ids == Enum.uniq(ids),
         prepared = %{bodies: bodies, scale: epoch.scale},
         :ok <-
           validate_span(
             prepared,
             Orbital.Foundation.Epoch.to_seconds(epoch),
             Orbital.Foundation.Epoch.to_seconds(epoch) + duration
           ) do
      {:ok, prepared}
    else
      false -> {:error, :invalid_third_body_configuration}
      error -> error
    end
  end

  def prepare(_, _), do: {:error, :invalid_third_body_configuration}

  defp valid_body?(
         {%module{axes: :eci_j2000, observer: observer, target: target}, gm, source},
         center
       )
       when module in [Ephemeris, AnalyticSun, Orbital.Astro.Environment.CR3BP.Source] and
              is_integer(observer) and is_integer(target) and
              is_binary(source) do
    observer != target and Ephemeris.body_name(observer) == Atom.to_string(center) and
      Arguments.finite_number?(gm) and gm > 0 and String.trim(source) != ""
  end

  defp valid_body?(_, _), do: false

  @impl true
  def validate_span(%{scale: scale, bodies: bodies}, start, stop) do
    with :ok <- EphemerisTime.continuous_span(scale, start, stop),
         lo when is_number(lo) <- EphemerisTime.tdb(start, scale),
         hi when is_number(hi) <- EphemerisTime.tdb(stop, scale) do
      Enum.reduce_while(bodies, :ok, fn {pos, _, _}, :ok ->
        cond do
          lo < pos.lo ->
            {:halt, {:error, {:outside_ephemeris_coverage, pos.target, pos.observer, lo}}}

          hi > pos.hi ->
            {:halt, {:error, {:outside_ephemeris_coverage, pos.target, pos.observer, hi}}}

          true ->
            {:cont, :ok}
        end
      end)
    end
  end

  @impl true
  def binding(p) do
    %{
      scale: p.scale,
      leap_seconds_sha256: if(p.scale == :utc, do: LeapSeconds.provenance().sha256),
      bodies:
        Enum.map(p.bodies, fn {pos, gm, source} ->
          %{
            target: pos.target,
            observer: pos.observer,
            axes: pos.axes,
            positions: pos.identity,
            gm_km3_s2: gm,
            gm_source: source
          }
          |> Ephemeris.describe_source(pos)
        end)
    }
  end

  @impl true
  def describe(p),
    do:
      Map.merge(__MODULE__.binding(p), %{
        model: :third_body_point_mass,
        position_only: true,
        positions_kind: :geometric,
        light_time: false,
        aberration: false
      })

  @impl true
  def position_handles(p), do: Enum.map(p.bodies, fn {h, _, _} -> {p.scale, h} end)

  @impl true
  def bind_positions(p, slots) do
    Map.put(
      p,
      :stage_bodies,
      Enum.zip_with(p.bodies, slots, fn {_, gm, label}, i -> {i, gm, label} end)
    )
  end

  @impl true
  def acceleration(p, t, r, _, stage) do
    with tdb when is_number(tdb) or tdb == :prepared <- StagePositions.time(t, p.scale, stage),
         do: sum_acceleration(Map.get(p, :stage_bodies, p.bodies), tdb, r, {0.0, 0.0, 0.0}, stage)
  end

  defp sum_acceleration([], _, _, a, _), do: a

  defp sum_acceleration([{pos, gm, _} | rest], t, r, a, stage) do
    with {_, _, _} = s <- StagePositions.position(pos, t, stage),
         {_, _, _} = value <- Kernel.evaluate(gm, s, r, false),
         do: sum_acceleration(rest, t, r, Vector3.add(a, value), stage)
  end

  @impl true
  def partials(p, t, r, _, stage, []) do
    with tdb when is_number(tdb) or tdb == :prepared <- StagePositions.time(t, p.scale, stage),
         do:
           gradient(
             Map.get(p, :stage_bodies, p.bodies),
             tdb,
             r,
             {0.0, 0.0, 0.0},
             {0, 0, 0, 0, 0, 0, 0, 0, 0},
             stage
           )
  end

  defp gradient([], _, _, a, g, _), do: {a, g, nil, []}

  defp gradient([{pos, gm, _} | rest], t, r, a, g, stage) do
    with {_, _, _} = s <- StagePositions.position(pos, t, stage),
         {{_, _, _} = value, matrix} <- Kernel.evaluate(gm, s, r, true) do
      sum = for(i <- 0..8, do: elem(g, i) + elem(matrix, i)) |> List.to_tuple()
      gradient(rest, t, r, Vector3.add(a, value), sum, stage)
    end
  end
end
