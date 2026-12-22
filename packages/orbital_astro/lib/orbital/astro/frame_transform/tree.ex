defmodule Orbital.Astro.FrameTransform.Tree do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation
  alias EarthOrientation.{Model, Matrix, CIPTable, Parameters, Timeline}
  alias Orbital.Astro.FrameTransform.Prepared
  alias Orbital.Foundation.{Frame, Epoch}

  @root Frame.gcrf()
  @bias Frame.earth_inertial_j2000()
  @mod_frame Frame.mod()
  @tod Frame.tod()
  @itrf Frame.itrf()
  @teme Frame.teme()
  @parents %{@bias => @root, @mod_frame => @root, @tod => @root, @itrf => @root, @teme => @itrf}
  @frames [@root | Map.keys(@parents)]
  @celestial @frames -- [@itrf, @teme]
  @bias_matrix Model.bias()

  def pairs(:model_only), do: pairs(@celestial)
  def pairs(:iers), do: pairs(@frames)

  def pairs(frames) when is_list(frames) do
    for a <- frames, b <- frames, a != b, do: %{source: a.name, target: b.name}
  end

  # Strip common ancestors at compile time. Each path contains child edges only.
  for src <- @frames, dst <- @frames, src != dst do
    ancestors = fn frame ->
      Stream.iterate(frame, &Map.get(@parents, &1)) |> Enum.take_while(& &1)
    end

    up = ancestors.(src)
    down = ancestors.(dst)
    common = Enum.find(up, &(&1 in down))

    path =
      for(f <- Enum.take_while(up, &(&1 != common)), do: {f, :inverse}) ++
        for f <- Enum.reverse(Enum.take_while(down, &(&1 != common))), do: {f, :forward}

    defp route(unquote(Macro.escape(src)), unquote(Macro.escape(dst))),
      do: unquote(Macro.escape(path))
  end

  defp route(_, _), do: []

  def prepare(src, @itrf, %Epoch{} = epoch, %Timeline{} = timeline) when src in [@root, @bias] do
    with {:ok, rotation} <- Timeline.rotation_at(timeline, epoch, src),
         do: {:ok, prepared_rotation(rotation)}
  end

  def prepare(src, dst, %Epoch{} = epoch, %Timeline{} = timeline) do
    with {:ok, p, _} <- timeline_parameters(timeline, epoch),
         do: prepare(src, dst, epoch, {:iers, p, timeline.cip})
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

  # Some paths (TEME/ITRF, MOD) do not query CIP. Respect the prepared
  # timeline span even when no celestial interpolation is needed.
  def timeline_parameters(%Timeline{cip: %CIPTable{} = table} = timeline, epoch) do
    with {:ok, p, _} = result <- Timeline.parameters(timeline, epoch),
         {:ok, tt} <- Epoch.convert(epoch, :tt, Parameters.time_options(p)) do
      if tt.seconds_since_j2000 >= table.first_tt_s and tt.seconds_since_j2000 <= table.last_tt_s,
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

  defp edge(@bias, _, _, _), do: {:ok, %Prepared{matrix: @bias_matrix}}

  defp edge(frame, epoch, p, cip) when frame in [@mod_frame, @tod] do
    opts = if p, do: Parameters.time_options(p), else: []

    with {:ok, tt} <- Epoch.convert(epoch, :tt, opts),
         {:ok, m} <- celestial(frame, tt.seconds_since_j2000, cip),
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
          do: Model.gmst82(epoch.seconds_since_j2000, dut1),
          else: Model.gmst82(ut1.seconds_since_j2000)

      w = Model.polar(p.xp_rad, p.yp_rad, 0)
      m = Matrix.transpose(Matrix.multiply(w, Matrix.rz(gmst)))
      {:ok, %Prepared{matrix: m, omega: {0, 0, -EarthOrientation.spin(p)}, ut1: ut1}}
    end
  end

  defp prepared_rotation(r) do
    %Prepared{
      matrix: Matrix.multiply(r.from_tirs, r.to_tirs),
      omega: Matrix.rotate(r.from_tirs, {0, 0, r.rate}),
      tt: r.tt,
      ut1: r.ut1
    }
  end

  defp celestial(@mod_frame, t, _), do: {:ok, Model.pmat06(Model.centuries(t))}
  defp celestial(@tod, t, :exact), do: {:ok, Model.pnm06a(Model.centuries(t))}
  defp celestial(@tod, t, table), do: CIPTable.tod(table, t)
end
