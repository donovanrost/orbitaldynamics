defmodule Orbital.Astro.ForceModels.GravityField do
  @moduledoc "Body-fixed spherical-harmonic gravity in the EME2000 integration frame."
  @behaviour Orbital.Astro.ForceModels.Force
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Astro.Environment.BodyFrame
  alias Orbital.Astro.ForceModels.GravityField.{Coefficients, Native, Tides}
  alias Orbital.Astro.ForceModels.GravityField.Kernel, as: FieldKernel
  alias Orbital.Foundation.Frame

  defmodule Prepared do
    @moduledoc "Opaque immutable field tables. Construct with GravityField.prepare_field/2."
    @derive {Inspect, only: [:description]}
    @opaque t :: %__MODULE__{module: module(), kernel: map(), description: map()}
    @enforce_keys [:module, :kernel, :description]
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

      {:ok, %Prepared{module: module, kernel: kernel, description: description}}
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
           Keyword.keyword?(opts) and
             Keyword.keys(opts) -- [:field, :body_frame, :backend, :tides] == [],
         true <- state.frame.orientation == :j2000,
         true <-
           not match?({:iers, _}, opts[:body_frame]) or
             state.frame == Frame.earth_inertial_j2000(),
         {:ok, orientation, desc} <- BodyFrame.prepare(opts[:body_frame], state.epoch),
         {:ok, prepared} <- resolve(opts[:field], outputs, opts[:backend]),
         :ok <- check_backend(prepared.description.backend) do
      Tides.prepare(
        prepared
        |> Map.put(:orientation, orientation)
        |> Map.update!(:description, &Map.put(&1, :body_frame, desc)),
        opts[:tides]
      )
    else
      {:error, _} = error -> error
      _ -> {:error, :invalid_gravity_field}
    end
  end

  def prepare(_, _, _), do: {:error, :invalid_gravity_field}

  defp resolve(%Prepared{description: d} = field, outputs, backend) do
    cond do
      backend != nil and backend != d.backend -> {:error, :gravity_backend_mismatch}
      d.layout != :both and d.layout != outputs -> {:error, :gravity_layout_mismatch}
      true -> {:ok, Map.from_struct(field)}
    end
  end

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

  @doc """
  Evaluate exact, fully normalized tide corrections at absolute seconds since
  J2000 in the prepared force's time scale. The returned map is keyed by
  {degree, order}. Missing terms have zero correction. This diagnostic skips
  interpolation even when the force uses it during propagation.
  """
  def tide_coefficients(%{tides: tides}, time) when is_number(time) do
    with {:ok, sample} <- Tides.sample(tides, time),
         do: {:ok, Tides.terms(Tides.inputs(tides, sample))}
  end

  def tide_coefficients(_, _), do: {:error, :invalid_tide_request}

  @impl true
  def validate_span(%{tides: tides}, first, last) do
    with {:ok, _} <- Tides.sample(tides, first), {:ok, _} <- Tides.sample(tides, last), do: :ok
  end

  def validate_span(_, _, _), do: :ok

  @impl true
  def orientation_handle(%{tides: _}), do: nil
  def orientation_handle(p), do: p.orientation
  @impl true
  def bind_orientation(p, slot), do: %{p | orientation: slot}

  @impl true
  def describe(p), do: p.description

  @impl true
  def acceleration(%{tides: tides} = p, t, r, _, _) do
    with {:ok, s} <- Tides.sample(tides, t),
         m = elem(s, 0),
         pos = Matrix.rotate(m, r),
         {_, _, _} = a <- p.module.acceleration(p.kernel, pos),
         {_, _, _} = delta <- Tides.evaluate(tides, s, pos, :acceleration),
         do: Matrix.rotate(Matrix.transpose(m), Tides.add(a, delta, 1.0))
  end

  def acceleration(p, t, r, _, stage) do
    with {:ok, {m, _, _, _}} <- BodyFrame.at(p.orientation, t, stage),
         {_, _, _} = a <- p.module.acceleration(p.kernel, Matrix.rotate(m, r)),
         do: Matrix.rotate(Matrix.transpose(m), a)
  end

  @impl true
  def partials(%{tides: tides} = p, t, r, _, _, []) do
    with {:ok, s} <- Tides.sample(tides, t),
         m = elem(s, 0),
         pos = Matrix.rotate(m, r),
         a when tuple_size(a) == 8 <- p.module.partials(p.kernel, pos),
         delta when tuple_size(delta) == 8 <- Tides.evaluate(tides, s, pos, :partials),
         do: rotate_partials(m, Tides.add(a, delta, 1.0))
  end

  def partials(p, t, r, _, stage, []) do
    with {:ok, {m, _, _, _}} <- BodyFrame.at(p.orientation, t, stage),
         a when tuple_size(a) == 8 <- p.module.partials(p.kernel, Matrix.rotate(m, r)),
         do: rotate_partials(m, a)
  end

  defp rotate_partials(m, {x, y, z, xx, xy, xz, yy, yz}) do
    mt = Matrix.transpose(m)

    {{a, b, c}, {d, e, f}, {g, h, i}} =
      mt
      |> Matrix.multiply({{xx, xy, xz}, {xy, yy, yz}, {xz, yz, -xx - yy}})
      |> Matrix.multiply(m)

    {Matrix.rotate(mt, {x, y, z}), {a, b, c, d, e, f, g, h, i}, nil, []}
  end
end
