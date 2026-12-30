defmodule Orbital.Astro.FrameTransform.Tree do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation
  alias EarthOrientation.{Model, Matrix, CIPTable, Parameters, Timeline}
  alias Orbital.Astro.FrameTransform.{Prepared, Kinematic}
  alias Orbital.Foundation.{Frame, Epoch}

  @root Frame.gcrf()
  @bias Frame.earth_inertial_j2000()
  @mod_frame Frame.mod()
  @tod Frame.tod()
  @itrf Frame.itrf()
  @teme Frame.teme()
  @mean Frame.mod_fk5()
  @true_date Frame.tod_fk5()
  @greenwich Frame.gtod_fk5()
  @chain %{@mean => @root, @true_date => @mean, @greenwich => @true_date, @bias => @root}
  @legacy Map.put(@chain, @itrf, @greenwich)
  @parents Map.merge(@chain, %{@mod_frame => @root, @tod => @root, @itrf => @root, @teme => @itrf})
  @frames [@root | Map.keys(@parents)]
  @celestial @frames -- [@itrf, @teme, @greenwich]
  @bias_matrix Model.bias()

  def pairs(:model_only), do: pairs(@celestial)
  def pairs(:fk5), do: pairs([@root | Map.keys(@legacy)])
  def pairs(:iers), do: pairs(@frames)

  def pairs(frames) when is_list(frames) do
    for a <- frames, b <- frames, a != b, do: %{source: a.name, target: b.name}
  end

  # Strip common ancestors at compile time. Each path contains child edges only.
  for {name, parents} <- [route: @parents, legacy_route: @legacy] do
    frames = [@root | Map.keys(parents)]
    labels = %{@mean => :precession, @true_date => :nutation, @greenwich => :sidereal}
    labels = if name == :legacy_route, do: Map.put(labels, @itrf, :polar), else: labels

    for src <- frames, dst <- frames, src != dst do
      ancestors = fn frame ->
        Stream.iterate(frame, &Map.get(parents, &1)) |> Enum.take_while(& &1)
      end

      up = ancestors.(src)
      down = ancestors.(dst)
      common = Enum.find(up, &(&1 in down))

      path =
        for(f <- Enum.take_while(up, &(&1 != common)), do: {f, :inverse}) ++
          for f <- Enum.reverse(Enum.take_while(down, &(&1 != common))), do: {f, :forward}

      # Collapse adjacent legacy edges so N80 and GAST share one series.
      path =
        path
        |> Enum.chunk_by(fn {f, _} -> Map.has_key?(labels, f) end)
        |> Enum.flat_map(fn [{frame, dir} | _] = group ->
          if Map.has_key?(labels, frame) do
            edges = Enum.map(group, fn {f, _} -> Map.fetch!(labels, f) end)
            [{if(dir == :inverse, do: Enum.reverse(edges), else: edges), dir}]
          else
            group
          end
        end)

      defp unquote(name)(unquote(Macro.escape(src)), unquote(Macro.escape(dst))),
        do: unquote(Macro.escape(path))
    end

    defp unquote(name)(_, _), do: []
  end

  def fk5_edges(src, dst, legacy?) do
    path = if legacy?, do: legacy_route(src, dst), else: route(src, dst)
    Enum.find_value(path, [], fn {f, _} -> if is_list(f), do: f end)
  end

  def prepare(src, dst, %Epoch{} = epoch, %Timeline{} = timeline)
      when (src in [@root, @bias] and dst == @itrf) or (src == @itrf and dst in [@root, @bias]) do
    Kinematic.prepare(src, dst, epoch, timeline) || scalar(src, dst, epoch, timeline)
  end

  def prepare(src, dst, %Epoch{} = epoch, %Timeline{} = timeline) do
    with {:ok, p, _} <- timeline_parameters(timeline, epoch),
         do: prepare(src, dst, epoch, {:iers, p, timeline.cip})
  end

  def prepare(src, dst, %Epoch{} = epoch, {:fk5, %Timeline{} = timeline, choice}) do
    with {:ok, p, _} <- timeline_parameters(timeline, epoch),
         do: prepare(src, dst, epoch, {:fk5, p, choice})
  end

  def prepare(src, dst, %Epoch{} = epoch, {:fk5, %Parameters{} = p, choice})
      when choice in [:none, :published_iau1980] do
    case legacy_route(src, dst) do
      [] -> {:error, {:unsupported_frame_transform, {src.name, dst.name}}}
      path -> traverse(path, epoch, p, choice, nil)
    end
  rescue
    ArithmeticError -> {:error, {:unsupported_state, :earth_orientation_out_of_range}}
  end

  def prepare(src, dst, epoch, %Parameters{} = p),
    do: prepare(src, dst, epoch, {:iers, p, :exact})

  def prepare(src, dst, %Epoch{} = epoch, policy) do
    with {:ok, p, cip} <- context(policy),
         path when path != [] <- route(src, dst),
         true <- allowed?(src, dst, policy) do
      traverse(path, epoch, p, cip, nil)
    else
      {:error, _} = error -> error
      _ -> {:error, {:unsupported_frame_transform, {src.name, dst.name}}}
    end
  rescue
    ArithmeticError -> {:error, {:unsupported_state, :earth_orientation_out_of_range}}
  end

  @doc false
  def scalar(src, @itrf, epoch, timeline) do
    with {:ok, rotation} <- Timeline.rotation_at(timeline, epoch, src),
         do: {:ok, prepared_rotation(rotation)}
  end

  def scalar(@itrf, dst, epoch, timeline) do
    with {:ok, p} <- Timeline.rotation_parameters(timeline, epoch, :state),
         do: prepare(@itrf, dst, epoch, {:iers, p, timeline.cip})
  end

  # Stations also need polar motion and the UT1 slope. The ITRF edge checks
  # the CIP bounds using the same TT that it returns to the caller.
  @doc false
  def from_itrf(timeline, epoch, dst) when dst in [@root, @bias] do
    with {:ok, p} <- Timeline.rotation_parameters(timeline, epoch, :state),
         {:ok, tr} <-
           Kinematic.prepare(@itrf, dst, epoch, timeline) ||
             prepare(@itrf, dst, epoch, {:iers, p, timeline.cip}) do
      {:ok, tr, p}
    end
  end

  def from_itrf(timeline, epoch, dst) do
    with {:ok, p, _} <- timeline_parameters(timeline, epoch),
         {:ok, tr} <- prepare(@itrf, dst, epoch, {:iers, p, timeline.cip}) do
      {:ok, tr, p}
    end
  end

  # Some paths (TEME/ITRF, MOD) do not query CIP. Respect the prepared
  # timeline span even when no celestial interpolation is needed.
  def timeline_parameters(%Timeline{cip: %CIPTable{} = table} = timeline, epoch) do
    with {:ok, p, _} = result <- Timeline.parameters(timeline, epoch),
         {:ok, tt} <- Epoch.convert(epoch, :tt, Parameters.time_options(p)) do
      if Epoch.to_seconds(tt) >= table.first_tt_s and Epoch.to_seconds(tt) <= table.last_tt_s,
        do: result,
        else: {:error, {:unsupported_time, :outside_cip_table}}
    end
  end

  def timeline_parameters(timeline, epoch), do: Timeline.parameters(timeline, epoch)

  defp context(policy) when policy in [:frame_bias, :model_only], do: {:ok, nil, :exact}

  defp context({:iers, p, _}) when not is_struct(p, Parameters),
    do: {:error, {:invalid_input, :earth_orientation_parameters}}

  defp context({:iers, p, cip}) when cip == :exact or is_struct(cip, CIPTable), do: {:ok, p, cip}
  defp context({:iers, _, _}), do: {:error, {:invalid_input, :cip_source}}
  defp context(_), do: {:error, {:invalid_input, :frame_transform_policy}}

  defp allowed?(a, b, :frame_bias), do: a in [@root, @bias] and b in [@root, @bias]
  defp allowed?(a, b, :model_only), do: a in @celestial and b in @celestial
  defp allowed?(_, _, _), do: true

  defp traverse([], _, _, _, result), do: {:ok, result}

  defp traverse([{frame, dir} | rest], epoch, p, cip, prev) do
    with {:ok, edge} <- edge(frame, epoch, p, cip) do
      next = if dir == :inverse, do: Prepared.inverse(edge), else: edge
      result = if prev, do: Prepared.compose(next, prev), else: next
      traverse(rest, epoch, p, cip, result)
    end
  end

  defp edge(edges, epoch, p, source) when is_list(edges) do
    choice = if is_nil(p) or source == :none, do: :none, else: :published_iau1980
    Orbital.Astro.FrameTransform.FK5.prepare(edges, epoch, p, choice)
  end

  defp edge(@bias, _, _, _), do: {:ok, %Prepared{matrix: @bias_matrix}}

  defp edge(frame, epoch, p, cip) when frame in [@mod_frame, @tod] do
    opts = if p, do: Parameters.time_options(p), else: []

    with {:ok, tt} <- Epoch.convert(epoch, :tt, opts),
         {:ok, m} <- celestial(frame, Epoch.to_seconds(tt), cip),
         do: {:ok, %Prepared{matrix: m, tt: tt}}
  end

  defp edge(@itrf, epoch, p, cip) do
    with {:ok, r} <- EarthOrientation.rotation(epoch, p, cip), do: {:ok, prepared_rotation(r)}
  end

  # The stored tree edge runs ITRF → TEME. Vallado's forward reduction runs in reverse.
  defp edge(@teme, epoch, p, _) do
    dut1 = p.supplied.ut1_utc_s

    with {:ok, ut1} <- Epoch.convert(epoch, :ut1, Parameters.time_options(p)) do
      gmst =
        if epoch.scale == :utc,
          do: Model.gmst82(Epoch.to_seconds(epoch), dut1),
          else: Model.gmst82(Epoch.to_seconds(ut1))

      w = Model.polar(p.xp_rad, p.yp_rad, 0)
      m = Matrix.transpose(Matrix.multiply(w, Matrix.rz(gmst)))
      {:ok, %Prepared{matrix: m, omega: {0, 0, -EarthOrientation.spin(p)}, ut1: ut1}}
    end
  end

  defp prepared_rotation(r) do
    %Prepared{
      matrix: Matrix.multiply(r.from_tirs, r.to_tirs),
      omega: r.omega,
      tt: r.tt,
      ut1: r.ut1
    }
  end

  defp celestial(@mod_frame, t, _), do: {:ok, Model.pmat06(Model.centuries(t))}
  defp celestial(@tod, t, :exact), do: {:ok, Model.pnm06a(Model.centuries(t))}
  defp celestial(@tod, t, table), do: CIPTable.tod(table, t)
end
