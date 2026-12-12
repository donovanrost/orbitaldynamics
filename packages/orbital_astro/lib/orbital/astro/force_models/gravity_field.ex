defmodule Orbital.Astro.ForceModels.GravityField do
  @moduledoc "Static body-fixed spherical-harmonic gravity in the EME2000 integration frame."
  @behaviour Orbital.Astro.ForceModels.Force
  alias Orbital.Astro.EarthOrientation.{Matrix, Timeline}
  alias Orbital.Astro.ForceModels.GravityField.{Coefficients, Native}
  alias Orbital.Astro.ForceModels.GravityField.Kernel, as: FieldKernel
  alias Orbital.Foundation.{Epoch, Frame}

  @impl true
  def prepare(opts, ctx), do: prepare(opts, ctx, :both)

  @impl true
  def prepare(opts, %{initial_state: state}, outputs) when is_list(opts) do
    with true <-
           Keyword.keyword?(opts) and Keyword.keys(opts) -- [:field, :body_frame, :backend] == [],
         %Coefficients{terms: terms, description: d} <- opts[:field],
         backend when backend in [:elixir, :native] <- Keyword.get(opts, :backend, :elixir),
         :ok <- check_backend(backend),
         true <- state.frame.orientation == :j2000,
         true <-
           not match?({:iers, _}, opts[:body_frame]) or
             state.frame == Frame.earth_inertial_j2000(),
         {:ok, orientation, desc} <- orientation(opts[:body_frame], state.epoch) do
      kernel = FieldKernel.prepare(terms, d.degree, d.order, d.radius_km, d.mu_km3_s2, outputs)

      {module, kernel} =
        if backend == :native, do: {Native, Native.pack(kernel)}, else: {FieldKernel, kernel}

      {:ok,
       %{
         kernel: kernel,
         module: module,
         orientation: orientation,
         description:
           Map.merge(d, %{
             model: :gravity_field,
             backend: backend,
             body_frame: desc,
             position_only: true,
             estimable_parameters: []
           })
       }}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_gravity_field}
    end
  end

  def prepare(_, _, _), do: {:error, :invalid_gravity_field}

  defp check_backend(:native),
    do: if(Native.available?(), do: :ok, else: {:error, :gravity_nif_not_loaded})

  defp check_backend(:elixir), do: :ok

  defp orientation({:iers, %Timeline{} = timeline}, epoch),
    do: {:ok, {:iers, timeline, epoch}, %{iers: Timeline.describe(timeline)}}

  defp orientation({:uniform_rotation, %Epoch{scale: scale} = epoch, theta, omega} = spec, %Epoch{
         scale: scale
       })
       when is_number(theta) and is_number(omega),
       do: {:ok, {:uniform_rotation, epoch.seconds_since_j2000, theta, omega}, spec}

  defp orientation(_, _), do: {:error, :invalid_body_frame}

  defp rotation({:iers, timeline, epoch}, t) do
    with {:ok, r} <-
           Timeline.rotation_at(
             timeline,
             %{epoch | seconds_since_j2000: t},
             Frame.earth_inertial_j2000()
           ),
         do: {:ok, Matrix.multiply(r.from_tirs, r.to_tirs)}
  end

  defp rotation({:uniform_rotation, origin, theta, omega}, t),
    do: {:ok, Matrix.rz(theta + (t - origin) * omega)}

  @impl true
  def describe(p), do: p.description

  @impl true
  def acceleration(p, t, r, _, _) do
    with {:ok, m} <- rotation(p.orientation, t),
         {_, _, _} = a <- p.module.acceleration(p.kernel, Matrix.rotate(m, r)),
         do: Matrix.rotate(Matrix.transpose(m), a)
  end

  @impl true
  def partials(p, t, r, _, _, []) do
    with {:ok, m} <- rotation(p.orientation, t),
         {x, y, z, xx, xy, xz, yy, yz} <- p.module.partials(p.kernel, Matrix.rotate(m, r)) do
      mt = Matrix.transpose(m)

      {{a, b, c}, {d, e, f}, {g, h, i}} =
        mt
        |> Matrix.multiply({{xx, xy, xz}, {xy, yy, yz}, {xz, yz, -xx - yy}})
        |> Matrix.multiply(m)

      {Matrix.rotate(mt, {x, y, z}), {a, b, c, d, e, f, g, h, i}, nil, []}
    end
  end
end
