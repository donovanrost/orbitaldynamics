defmodule Orbital.Astro.ForceModels.GravityField.Coefficients do
  @moduledoc "Static, fully normalized geocentric gravity coefficients and their source identity."
  @enforce_keys [:description, :terms]
  defstruct @enforce_keys

  @doc "Read a local ICGEM or NGA coefficient file, retaining the requested triangle."
  def load(path, opts) do
    File.open(path, [:read, :binary], fn io ->
      decode(IO.binstream(io, 65536), opts)
    end)
    |> case do
      {:ok, result} -> result
      error -> error
    end
  end

  @doc "Read coefficient bytes with the same semantics as load/2."
  def parse(bytes, opts) when is_binary(bytes) do
    bytes
    |> Stream.unfold(fn
      "" -> nil
      <<chunk::binary-size(65536), rest::binary>> -> {chunk, rest}
      last -> {last, ""}
    end)
    |> decode(opts)
  end

  defp decode(chunks, opts) do
    unless is_list(opts) and Keyword.keyword?(opts), do: fail(:invalid_gravity_options)

    keys =
      [:degree, :order, :format] ++
        if(opts[:format] == :nga,
          do: [:modelname, :mu_km3_s2, :radius_km, :tide_system],
          else: []
        )

    unless Keyword.keys(opts) -- keys == [], do: fail(:invalid_gravity_options)
    degree = opts[:degree]
    order = Keyword.get(opts, :order, degree)
    format = Keyword.get(opts, :format, :icgem)

    unless is_integer(degree) and degree in 0..360 and is_integer(order) and order in 0..degree and
             format in [:icgem, :nga],
           do: fail(:invalid_gravity_options)

    state = %{
      header: %{},
      data: format == :nga,
      terms: %{},
      degree: degree,
      order: order,
      max_n: -1,
      degree_one_present: false,
      max_m: -1,
      format: format
    }

    {state, tail, hash} =
      Enum.reduce(chunks, {state, "", :crypto.hash_init(:sha256)}, fn chunk, {s, tail, h} ->
        [pending | lines] = :binary.split(tail <> chunk, "\n", [:global]) |> Enum.reverse()
        {Enum.reduce(Enum.reverse(lines), s, &line/2), pending, :crypto.hash_update(h, chunk)}
      end)

    s = line(tail, state)
    unless s.data, do: fail(:missing_end_of_head)
    meta = metadata(format, s, opts)

    if degree > meta.available_degree or s.max_n > meta.available_degree,
      do: fail(:invalid_gravity_degree)

    terms =
      for n <- 0..degree, m <- 0..min(n, order), into: %{} do
        pair =
          case Map.fetch(s.terms, {n, m}) do
            {:ok, p} -> p
            :error when n == 1 and not s.degree_one_present -> {0.0, 0.0}
            :error when n == 0 and format == :nga -> {1.0, 0.0}
            :error -> fail({:missing_coefficient, n, m})
          end

        {{n, m}, pair}
      end

    desc =
      Map.merge(meta, %{
        degree: degree,
        order: order,
        available_order: max(0, s.max_m),
        format: format,
        normalization: :fully_normalized,
        sha256: Base.encode16(:crypto.hash_final(hash), case: :lower)
      })

    {:ok, %__MODULE__{description: desc, terms: terms}}
  catch
    {:gravity_error, reason} -> {:error, reason}
  end

  @header ~w(product_type modelname earth_gravity_constant radius max_degree norm tide_system errors format)
  defp line(bytes, s) do
    case String.split(bytes) do
      [] ->
        s

      ["begin_of_head" | _] when not s.data ->
        %{s | header: %{}}

      ["end_of_head" | _] when not s.data ->
        %{s | data: true}

      [key, value | _] when not s.data and key in @header ->
        %{s | header: Map.put(s.header, key, value)}

      _ when not s.data ->
        s

      [key | _] when key in ~w(gfct trnd asin acos dot) ->
        fail(:time_variable_gravity)

      ["gfc" | fields] when s.format == :icgem ->
        coefficient(fields, s)

      fields when s.format == :nga ->
        coefficient(fields, s)

      _ ->
        s
    end
  end

  defp coefficient([n, m, c, sin | _], s) do
    n = integer(n)
    m = integer(m)
    unless m >= 0 and n >= m, do: fail(:invalid_gravity_index)

    terms =
      if n <= s.degree and m <= s.order do
        if Map.has_key?(s.terms, {n, m}), do: fail({:duplicate_coefficient, n, m})
        pair = {number(c), number(sin)}
        if m == 0 and elem(pair, 1) != 0, do: fail(:invalid_zonal_sine)
        Map.put(s.terms, {n, m}, pair)
      else
        s.terms
      end

    %{
      s
      | terms: terms,
        degree_one_present: s.degree_one_present or n == 1,
        max_n: max(n, s.max_n),
        max_m: max(m, s.max_m)
    }
  end

  defp coefficient(_, _), do: fail(:invalid_gravity_row)

  defp metadata(:icgem, %{header: h}, _) do
    unless h["product_type"] == "gravity_field" and h["format"] in [nil, "icgem1.0", "icgem2.0"],
      do: fail(:unsupported_gravity_format)

    unless h["norm"] in [nil, "fully_normalized"], do: fail(:unsupported_gravity_normalization)

    meta(
      h["modelname"],
      number(h["earth_gravity_constant"]) / 1.0e9,
      number(h["radius"]) / 1000,
      h["tide_system"] || "unknown",
      integer(h["max_degree"])
    )
  end

  defp metadata(:nga, s, opts),
    do: meta(opts[:modelname], opts[:mu_km3_s2], opts[:radius_km], opts[:tide_system], s.max_n)

  defp meta(name, mu, radius, tide, degree) do
    unless is_binary(name) and name != "" and is_number(mu) and mu > 0 and
             is_number(radius) and radius > 0, do: fail(:invalid_gravity_metadata)

    tides = ~w(tide_free zero_tide mean_tide unknown)a

    tide =
      Enum.find(tides, fn t -> tide in [t, Atom.to_string(t)] end) || fail(:invalid_tide_system)

    %{
      modelname: name,
      mu_km3_s2: mu,
      radius_km: radius,
      tide_system: tide,
      available_degree: degree
    }
  end

  defp integer(x) when is_binary(x) do
    case Integer.parse(x) do
      {v, ""} -> v
      _ -> fail(:invalid_gravity_integer)
    end
  end

  defp integer(_), do: fail(:invalid_gravity_integer)

  defp number(x) when is_binary(x) do
    case Float.parse(String.replace(x, ["D", "d"], "e")) do
      {v, ""} -> v
      _ -> fail(:invalid_gravity_number)
    end
  end

  defp number(_), do: fail(:invalid_gravity_number)
  defp fail(reason), do: throw({:gravity_error, reason})
end
