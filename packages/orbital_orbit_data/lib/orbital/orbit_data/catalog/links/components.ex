defmodule Orbital.OrbitData.Catalog.Links.Components do
  @moduledoc false
  import Bitwise
  alias Orbital.OrbitData.Catalog.{Store, Links.Edges}

  # Mutable columns are private to construction. Freeze row → root, per-root
  # flags and linked lists into shareable binaries, never retain atomics.
  defstruct [:roots, :flags, :rows, :edges, :activity, :counts, :selected, :choices]
  @unsafe [partial: 1, multi_match: 2, conflicting: 4, ambiguous: 8]
  @active 0
  @partial 1
  @inactive 2
  @cycle 4

  def build(s, edges, window, subject, primary, policy) do
    n = s.count + 1
    parent = :atomics.new(n, [])
    flags = :atomics.new(n, [])
    Enum.each(1..n, &:atomics.put(parent, &1, -1))

    {activity, partial, inactive, cycles, dangling, multi} =
      activate(s, edges, window, parent, flags)

    roots =
      for i <- 0..(n - 1), into: <<>> do
        r = root(parent, i)
        f = get(flags, i)
        if f != 0, do: mark(flags, r, f)
        <<r::32>>
      end

    rows = lists(n, n, fn i -> read(roots, i) end)

    links =
      lists(n, edges.count, fn i ->
        if (:binary.at(activity, i) &&& 3) == @active do
          {a, b} = Edges.endpoints(edges, i)
          if a >= 0 and b >= 0, do: read(roots, a)
        end
      end)

    ranks = Map.new(Enum.with_index(Map.get(policy, "representatives", [])))
    owner = if policy["exclude_primary"], do: read(roots, subject)

    {choices, conflicts, ambiguous} =
      classify(s, primary, edges, {roots, rows, links, flags}, owner, ranks, n)

    selected =
      for i <- 0..(s.count - 1)//1,
          keep?(choices, read(roots, i), i, owner, subject),
          into: <<>>,
          do: <<i::32>>

    counts = %{
      "active" => edges.count - partial - inactive,
      "partial" => partial,
      "inactive" => inactive,
      "cycle" => cycles,
      "dangling" => dangling,
      "multi_match" => multi,
      "conflicting_components" => conflicts,
      "ambiguous_components" => ambiguous,
      "selected" => div(byte_size(selected), 4)
    }

    %__MODULE__{
      roots: roots,
      flags: for(i <- 0..(n - 1), into: <<>>, do: <<get(flags, i)>>),
      rows: rows,
      edges: links,
      activity: activity,
      counts: counts,
      selected: selected,
      choices: choices
    }
  end

  defp activate(s, edges, window, parent, flags) do
    init = {<<>>, 0, 0, 0, 0, 0}

    Edges.reduce(edges, init, fn i, a, b, {data, p, x, c, d, m} ->
      kind = activity(edges.spans[i], window)
      many = a == -2 or b == -2

      if kind != @inactive and (many or kind == @partial) do
        mask = bit(many, 2) ||| bit(kind == @partial, 1)
        ids = if many, do: Edges.record(edges, i).assertion["ids"]

        for {row, j} <- [{a, 0}, {b, 1}] do
          cond do
            row >= 0 ->
              mark(flags, row, mask)

            row == -2 ->
              for r <- Edges.rows(s, Edges.id(Enum.at(ids, j))), do: mark(flags, r, mask)

            true ->
              :ok
          end
        end
      end

      cycle = kind == @active and a >= 0 and b >= 0 and union(parent, a, b)

      {<<data::binary, kind ||| bit(cycle, @cycle)>>, p + bit(kind == @partial, 1),
       x + bit(kind == @inactive, 1), c + bit(cycle, 1), d + bit(a == -1 or b == -1, 1),
       m + bit(many, 1)}
    end)
  end

  defp classify(s, primary, edges, {roots, rows, links, flags}, owner, ranks, n) do
    ns = fn i ->
      if i == s.count, do: primary && elem(primary, 0), else: elem(Store.id(s.store, i), 0)
    end

    for r <- 0..(n - 1), reduce: {<<>>, 0, 0} do
      {data, c, a} ->
        if read(roots, r) == r do
          members = items(rows, r)

          names = Enum.map(members, ns)
          conflict = length(Enum.uniq(names)) != length(names)
          ambiguity = conflict and fanout?(edges, items(links, r), ns)
          if conflict, do: mark(flags, r, 4 ||| bit(ambiguity, 8))

          winner = choose(get(flags, r) != 0, owner == r, members, names, ranks, s.count)
          {<<data::binary, winner::signed-32>>, c + bit(conflict, 1), a + bit(ambiguity, 1)}
        else
          {<<data::binary, -1::signed-32>>, c, a}
        end
    end
  end

  # -1 keeps all rows, -2 excludes the subject component, otherwise a row wins.
  defp choose(unsafe, exclude, members, names, ranks, count) do
    cond do
      unsafe ->
        -1

      exclude ->
        -2

      map_size(ranks) == 0 or length(members) == 1 ->
        -1

      true ->
        Enum.zip(members, names)
        |> Enum.reduce({nil, -1}, fn {row, name}, {rank, _} = best ->
          k = ranks[name]

          if row < count and not is_nil(k) and (is_nil(rank) or k < rank),
            do: {k, row},
            else: best
        end)
        |> elem(1)
    end
  end

  defp keep?(choices, r, i, owner, subject) do
    choice = read(choices, r)
    (choice == -1 or choice == i) and not (r == owner and i == subject)
  end

  defp activity(nil, _), do: @active

  defp activity({a, b}, {lo, hi}) do
    cond do
      (a != nil and a > hi) or (b != nil and b < lo) -> @inactive
      (a != nil and a > lo) or (b != nil and b < hi) -> @partial
      true -> @active
    end
  end

  defp bit(true, b), do: b
  defp bit(false, _), do: 0
  defp get(col, i), do: :atomics.get(col, i + 1)
  defp put(col, i, v), do: :atomics.put(col, i + 1, v)
  defp mark(col, i, v), do: put(col, i, get(col, i) ||| v)

  defp root(parent, i) do
    p = get(parent, i)

    if p < 0 do
      i
    else
      r = root(parent, p)
      if r != p, do: put(parent, i, r)
      r
    end
  end

  # Negative root values are sizes. Union by size bounds recursion depth.
  defp union(parent, a, b) do
    x = root(parent, a)
    y = root(parent, b)

    if x == y do
      true
    else
      sx = get(parent, x)
      sy = get(parent, y)
      {large, small} = if sx <= sy, do: {x, y}, else: {y, x}
      put(parent, large, sx + sy)
      put(parent, small, large)
      false
    end
  end

  defp fanout?(edges, indices, ns) do
    Enum.reduce_while(indices, %{}, fn i, seen ->
      {a, b} = Edges.endpoints(edges, i)
      ka = {a, ns.(b)}
      kb = {b, ns.(a)}

      if Map.get(seen, ka, b) != b or Map.get(seen, kb, a) != a do
        {:halt, true}
      else
        {:cont, seen |> Map.put(ka, b) |> Map.put(kb, a)}
      end
    end) == true
  end

  # Zero is the list terminator, all links are one-based.
  defp lists(n, count, key) do
    heads = :atomics.new(n, [])

    next =
      for i <- 0..(count - 1)//1, into: <<>> do
        case key.(i) do
          nil ->
            <<0::32>>

          r ->
            prev = get(heads, r)
            put(heads, r, i + 1)
            <<prev::32>>
        end
      end

    {for(i <- 0..(n - 1), into: <<>>, do: <<get(heads, i)::32>>), next}
  end

  defp read(data, i) do
    <<_::binary-size(^i * 4), v::signed-32, _::binary>> = data
    v
  end

  defp items({heads, next}, r), do: collect(next, read(heads, r), [])
  defp collect(_, 0, acc), do: acc
  defp collect(next, i, acc), do: collect(next, read(next, i - 1), [i - 1 | acc])
  def root_of(c, i), do: read(c.roots, i)

  def reasons(c, r),
    do: for({name, mask} <- @unsafe, (:binary.at(c.flags, r) &&& mask) != 0, do: name)

  def members(c, r), do: items(c.rows, r)
  def indices(c, r), do: items(c.edges, r)
  def choice(c, r), do: read(c.choices, r)

  def status(c, i) do
    v = :binary.at(c.activity, i)
    {elem({:active, :partial, :inactive}, v &&& 3), (v &&& @cycle) != 0}
  end
end
