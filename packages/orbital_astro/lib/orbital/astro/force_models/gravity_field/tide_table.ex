defmodule Orbital.Astro.ForceModels.GravityField.TideTable do
  @moduledoc """
  Fully normalized ocean potential or Desai ocean pole coefficients.
  Load with a required degree, optional order and optional source constants
  (`mu_km3_s2`, `radius_km`). The default potential unit comes from the header.
  """
  alias Orbital.Astro.ForceModels.GravityField.Admittance
  alias Orbital.Astro.Tides.Phases
  @derive {Inspect, only: [:description]}
  defstruct [:description, :blocks, :weights]
  @love %{2 => -0.3075, 3 => -0.195, 4 => -0.132, 5 => -0.1032, 6 => -0.0892}
  @mu 398_600.4418
  @radius 6378.1366
  @factor 7.292115e-5 ** 2 * 6_378_136.6 ** 4 / 3.986004418e14 * 4 * :math.pi() * 6.673e-11 * 1025 /
            9.7803278 * :math.pi() / 648_000

  def load(path, kind, opts) do
    case File.open(path, [:read, :binary, :read_ahead], fn io ->
           decode(IO.binstream(io, :line), kind, opts)
         end) do
      {:ok, result} -> result
      error -> error
    end
  end

  def parse(bytes, kind, opts) do
    stream =
      Stream.unfold(bytes, fn
        "" ->
          nil

        b ->
          case :binary.split(b, "\n") do
            [last] -> {last, ""}
            [line, rest] -> {line <> "\n", rest}
          end
      end)

    decode(stream, kind, opts)
  end

  defp fail(i, key, reason), do: throw({:error, %{line: i, field: key, reason: reason}})

  defp decode(stream, kind, opts) do
    keys =
      case kind do
        :ocean -> [:unit, :admittance]
        :desai -> [:load_love]
        _ -> fail(1, :format, :invalid)
      end

    unless Keyword.keyword?(opts) and
             Keyword.keys(opts) -- (keys ++ [:degree, :order, :radius_km, :mu_km3_s2]) == [],
           do: fail(1, :options, :invalid)

    n = opts[:degree]
    m = Keyword.get(opts, :order, n)

    unless is_integer(n) and n in 2..360 and is_integer(m) and m in 0..n,
      do: fail(1, :truncation, :invalid)

    for k <- [:radius_km, :mu_km3_s2, :unit], Keyword.has_key?(opts, k) do
      unless is_number(opts[k]) and opts[k] > 0, do: fail(1, k, :invalid)
    end

    love = Keyword.get(opts, :load_love, %{})
    unless is_map(love), do: fail(1, :load_love, :invalid)

    rates =
      if kind == :desai do
        for j <- 2..n, into: %{} do
          k = Map.get(love, j, @love[j])
          unless is_number(k), do: fail(1, :load_love, {:missing, j})
          {j, k}
        end
      end

    init = %{
      kind: kind,
      n: n,
      m: m,
      unit: opts[:unit],
      hash: :crypto.hash_init(:sha256),
      rows: %{},
      ids: [],
      seen: %{},
      love: rates
    }

    state =
      stream
      |> Stream.with_index(1)
      |> Enum.reduce(init, fn {line, i}, s ->
        read(String.trim(line), i, %{s | hash: :crypto.hash_update(s.hash, line)})
      end)

    if state.ids == [], do: fail(1, :coefficients, :empty)
    if not Enum.any?(state.seen, fn {{_, j}, _} -> j >= n end), do: fail(1, :degree, :unavailable)
    ids = Enum.reverse(state.ids)

    blocks =
      for id <- ids do
        rows = state.rows[id]

        for j <- 2..n, k <- 0..min(j, m), into: <<>> do
          {a, b, c, d} = Map.get(rows, {j, k}, {0.0, 0.0, 0.0, 0.0})
          <<a::float-native, b::float-native, c::float-native, d::float-native>>
        end
      end

    desc = %{
      model: kind,
      degree: n,
      order: m,
      degree_one: :excluded,
      sha256: Base.encode16(:crypto.hash_final(state.hash), case: :lower),
      radius_km: Keyword.get(opts, :radius_km, if(kind == :desai, do: @radius)),
      mu_km3_s2: Keyword.get(opts, :mu_km3_s2, if(kind == :desai, do: @mu))
    }

    {weights, details} =
      if kind == :ocean do
        {w, a} = Admittance.prepare(Keyword.get(opts, :admittance, :none), ids)
        {w, %{unit: state.unit, admittance: a, majors: length(ids), waves: length(w)}}
      else
        for j <- 2..n,
            k <- 0..min(j, m),
            not Map.has_key?(state.rows.desai, {j, k}),
            do: fail(1, :coefficients, {:missing, j, k})

        {nil, %{load_love: Enum.sort(rates), gamma: {0.687, 0.0036}, constants: :desai_2004}}
      end

    {:ok, %__MODULE__{description: Map.merge(desc, details), blocks: blocks, weights: weights}}
  rescue
    ArithmeticError -> {:error, %{line: 1, field: :coefficients, reason: :overflow}}
  catch
    {:error, _} = error -> error
  end

  defp read("", _, s), do: s
  defp read("#" <> _, _, s), do: s

  defp read("Coefficients" <> _ = line, i, %{kind: :ocean, ids: []} = s) do
    case Regex.run(~r/unit\s*=\s*10\s*\^\s*(-?\d+)/i, line) do
      [_, exp] ->
        exponent = String.to_integer(exp)
        unless exponent in -300..0, do: fail(i, :unit, :invalid)
        u = :math.pow(10, exponent)
        if s.unit && s.unit != u, do: fail(i, :unit, :conflict)
        %{s | unit: u}

      _ ->
        fail(i, :unit, :invalid)
    end
  end

  for prefix <- ["Ocean tide model:", "(long period", "Doodson"] do
    defp read(unquote(prefix) <> _, _, %{kind: :ocean, ids: []} = s), do: s
  end

  defp read("n " <> _, _, %{kind: :desai, ids: []} = s), do: s

  defp read(line, i, s) do
    case {s.kind, String.split(line)} do
      {:ocean, [id, _, n, m, a, b, c, d]} ->
        unless s.unit, do: fail(i, :unit, :missing)
        wave = Phases.multipliers(id) || fail(i, :doodson, :invalid)
        row(s, i, wave, n, m, [a, b, c, d])

      {:desai, [n, m, a, b, c, d]} ->
        row(s, i, :desai, n, m, [a, b, c, d])

      _ ->
        fail(i, :row, :invalid_columns)
    end
  rescue
    ArithmeticError -> fail(i, :coefficients, :overflow)
  end

  defp row(s, i, id, nstr, mstr, values) do
    n = index(nstr, i, :degree)
    m = index(mstr, i, :order)
    if n < 1 or n > 10000 or m > n, do: fail(i, :indices, :invalid)
    # One bit per order, including rows above the requested truncation.
    key = {id, n}
    mask = Map.get(s.seen, key, 0)
    bit = Bitwise.bsl(1, m)
    if Bitwise.band(mask, bit) != 0, do: fail(i, :coefficients, :duplicate)
    s = %{s | seen: Map.put(s.seen, key, Bitwise.bor(mask, bit))}

    [a, b, c, d] =
      Enum.map(values, fn value ->
        case Float.parse(String.replace(value, ["D", "d"], "e")) do
          {x, ""} -> x
          _ -> fail(i, :coefficients, :invalid_number)
        end
      end)

    if n > 1 and n <= s.n and m <= s.m do
      tuple =
        if id == :desai do
          r = @factor * (1 + s.love[n]) / (2 * n + 1)
          {r * a, r * b, r * c, r * d}
        else
          u = s.unit
          {u * (a + c), u * (b - d), u * (b + d), u * (c - a)}
        end

      tuple = if m == 0, do: {elem(tuple, 0), 0.0, elem(tuple, 2), 0.0}, else: tuple
      ids = if Map.has_key?(s.rows, id), do: s.ids, else: [id | s.ids]
      rows = Map.put(Map.get(s.rows, id, %{}), {n, m}, tuple)
      %{s | ids: ids, rows: Map.put(s.rows, id, rows)}
    else
      s
    end
  end

  defp index(str, i, k) do
    case Integer.parse(str) do
      {v, ""} when v >= 0 -> v
      _ -> fail(i, k, :invalid)
    end
  end

  @doc false
  def bind(%{description: d} = table, mu, radius) do
    a = (d.mu_km3_s2 || mu) / mu
    b = (d.radius_km || radius) / radius

    blocks =
      if a == 1 and b == 1 do
        table.blocks
      else
        factors = for n <- 2..d.degree, _ <- 0..min(n, d.order), do: a * :math.pow(b, n)
        for data <- table.blocks, do: rescale(data, factors, <<>>)
      end

    %{table | blocks: blocks, description: Map.merge(d, %{mu_ratio: a, radius_ratio: b})}
  end

  defp rescale(<<>>, [], out), do: out

  defp rescale(
         <<a::float-native, b::float-native, c::float-native, d::float-native, rest::binary>>,
         [k | ks],
         out
       ),
       do:
         rescale(
           rest,
           ks,
           <<out::binary, a * k::float-native, b * k::float-native, c * k::float-native,
             d * k::float-native>>
         )

  @doc false
  def factors(%{weights: nil}, {x, y}), do: [{x * 0.687 + y * 0.0036, y * 0.687 - x * 0.0036}]

  def factors(t, args),
    do: Admittance.factors(t.weights, length(t.blocks), args) |> Tuple.to_list()

  @doc false
  def terms(t, args) do
    d = t.description

    values =
      Enum.zip_reduce(
        t.blocks,
        factors(t, args),
        :binary.copy(<<0>>, div(byte_size(hd(t.blocks)), 2)),
        fn block, {x, y}, acc -> sum(block, acc, x, y, <<>>) end
      )

    keys = for n <- 2..d.degree, m <- 0..min(n, d.order), do: {n, m}
    Map.new(Enum.zip(keys, for(<<c::float-native, s::float-native <- values>>, do: {c, s})))
  end

  defp sum(<<>>, <<>>, _, _, out), do: out

  defp sum(
         <<a::float-native, b::float-native, c::float-native, d::float-native, r::binary>>,
         <<u::float-native, v::float-native, t::binary>>,
         x,
         y,
         out
       ),
       do:
         sum(
           r,
           t,
           x,
           y,
           <<out::binary, u + a * x + c * y::float-native, v + b * x + d * y::float-native>>
         )
end
