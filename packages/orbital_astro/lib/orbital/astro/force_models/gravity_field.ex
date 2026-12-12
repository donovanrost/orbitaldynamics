defmodule Orbital.Astro.ForceModels.GravityField do
  @moduledoc "Static body-fixed spherical-harmonic gravity in the EME2000 integration frame."
  @behaviour Orbital.Astro.ForceModels.Force
  alias Orbital.Astro.EarthOrientation.{Matrix, Timeline}
  alias Orbital.Astro.ForceModels.GravityField.{Coefficients, Native}
  alias Orbital.Astro.ForceModels.GravityField.Kernel, as: FieldKernel
  alias Orbital.Foundation.{Epoch, Frame}

  defmodule Prepared do
    @moduledoc "Opaque immutable field tables. Construct with GravityField.prepare_field/2."
    @opaque t :: %__MODULE__{resolve: function()}
    @enforce_keys [:resolve]
    defstruct @enforce_keys
  end

  @doc """
  Build the coefficient tables once for reuse across configurations and shards.
  Select outputs (:acceleration, :partials, or the default :both) and backend
  (:elixir or :native). A partials evaluation includes acceleration.
  """
  def prepare_field(field, opts \\ [])

  def prepare_field(
        %Coefficients{
          terms: terms,
          description: %{degree: n, order: m, radius_km: radius, mu_km3_s2: mu} = d
        },
        opts
      )
      when is_list(opts) and is_map(terms) and is_integer(n) and n in 0..360 and is_integer(m) and
             m >= 0 and m <= n and is_number(radius) and radius > 0 and is_number(mu) and mu > 0 do
    with true <- Keyword.keyword?(opts) and Keyword.keys(opts) -- [:backend, :outputs] == [],
         backend when backend in [:elixir, :native] <- Keyword.get(opts, :backend, :elixir),
         layout when layout in [:both, :acceleration, :partials] <-
           Keyword.get(opts, :outputs, :both),
         :ok <- check_backend(backend) do
      kernel = FieldKernel.prepare(terms, d.degree, d.order, d.radius_km, d.mu_km3_s2, layout)

      {module, kernel} =
        if backend == :native, do: {Native, Native.pack(kernel)}, else: {FieldKernel, kernel}

      digest =
        :crypto.hash(:sha256, :erlang.term_to_binary(terms, [:deterministic]))
        |> Base.encode16(case: :lower)

      description =
        Map.merge(d, %{
          coefficients_sha256: digest,
          backend: backend,
          layout: layout,
          model: :gravity_field,
          position_only: true,
          estimable_parameters: []
        })

      # Keep the derived coefficients and their binding identity together.
      # A caller editing source terms prepares a new field with a new digest.
      resolve = fn output, requested ->
        cond do
          requested != nil and requested != backend -> {:error, :gravity_backend_mismatch}
          layout != :both and layout != output -> {:error, :gravity_layout_mismatch}
          true -> {:ok, %{module: module, kernel: kernel, description: description}}
        end
      end

      {:ok, %Prepared{resolve: resolve}}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_gravity_field}
    end
  end

  def prepare_field(_, _), do: {:error, :invalid_gravity_field}

  @impl true
  def prepare(opts, ctx), do: prepare(opts, ctx, :both)

  @impl true
  def prepare(opts, %{initial_state: state}, outputs) when is_list(opts) do
    with true <-
           Keyword.keyword?(opts) and Keyword.keys(opts) -- [:field, :body_frame, :backend] == [],
         true <- state.frame.orientation == :j2000,
         true <-
           not match?({:iers, _}, opts[:body_frame]) or
             state.frame == Frame.earth_inertial_j2000(),
         {:ok, orientation, desc} <- orientation(opts[:body_frame], state.epoch),
         {:ok, prepared} <- resolve(opts[:field], outputs, opts[:backend]),
         :ok <- check_backend(prepared.description.backend) do
      {:ok,
       prepared
       |> Map.put(:orientation, orientation)
       |> Map.update!(:description, &Map.put(&1, :body_frame, desc))}
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_gravity_field}
    end
  end

  def prepare(_, _, _), do: {:error, :invalid_gravity_field}

  defp resolve(%Prepared{resolve: resolve}, outputs, backend), do: resolve.(outputs, backend)

  defp resolve(%Coefficients{} = field, outputs, backend) do
    with {:ok, prepared} <- prepare_field(field, outputs: outputs, backend: backend || :elixir),
         do: resolve(prepared, outputs, backend)
  end

  defp resolve(_, _, _), do: {:error, :invalid_gravity_field}

  # The numerical binding also includes describe/1. Keep the complete timeline
  # here because its interpolation table can differ for the same EOP source.
  @impl true
  def binding(p), do: p.orientation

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
