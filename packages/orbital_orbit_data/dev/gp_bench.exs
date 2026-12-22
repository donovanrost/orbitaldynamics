# ERL_FLAGS='+S 2:2' /usr/bin/time -l mix run dev/gp_bench.exs kvn 30000 default
Code.require_file("tle_members.exs", __DIR__)
alias Orbital.Ccsds.Omm
alias Orbital.OrbitData.Catalog

defmodule GpBench do
  def members("tle", n), do: TleMembers.members(n)

  def members(fmt, n) do
    file = File.read!(Path.join(__DIR__, "../test/fixtures/gp/verification." <> fmt))

    {rows, open, sep, close, decl} =
      case fmt do
        "json" ->
          {Enum.map(JSON.decode!(file), &JSON.encode!/1), "[", ",", "]", %{format: :gp_json}}

        "xml" ->
          {String.split(file, ["<ndm>\n", "</ndm>\n", "</omm>\n"], trim: true)
           |> Enum.map(&(&1 <> "</omm>")), "<ndm>", "\n", "</ndm>", omm()}

        "kvn" ->
          {String.split(file, "\n\nCCSDS_OMM_VERS")
           |> Enum.with_index(fn r, i -> if i == 0, do: r, else: "CCSDS_OMM_VERS" <> r end), "",
           "\n\n", "", omm()}
      end

    input =
      for i <- 0..(n - 1) do
        id = Integer.to_string(i + 1)

        designator =
          "2024-" <>
            String.pad_leading(Integer.to_string(rem(i, 1000)), 3, "0") <>
            <<?A + div(i, 26000), ?A + rem(div(i, 1000), 26)>>

        Enum.at(rows, rem(i, 3))
        |> then(
          &Regex.replace(~r/(NORAD_CAT_ID[ ">:=]+)\d+/, &1, fn _, prefix -> prefix <> id end)
        )
        |> String.replace(~r/\d{4}-\d{3}[A-Z]/, designator)
      end

    [
      {"gp", IO.iodata_to_binary([open, Enum.intersperse(input, sep), close]),
       Map.put(decl, :namespace, "SATCAT")}
    ]
  end

  defp omm, do: %{format: :omm, options: [profile: :gp_producer]}

  def build(members, n) do
    {:ok, s} = Catalog.ingest(members, source: "synthetic")
    ^n = tuple_size(s.entries)
    s
  end

  def verify(n) do
    [a, b, c] =
      for fmt <- ~w(kvn xml json) do
        members(fmt, n) |> build(n) |> Map.take([:entries, :primary, :aliases])
      end

    true = a === b and b === c
  end

  def measure(fun, n, heap, runs) do
    opts = if heap == "sized", do: [min_heap_size: 600 * n], else: []
    parent = self()

    sample = fn ->
      pid =
        :erlang.spawn_opt(
          fn ->
            {us, _} = :timer.tc(fun)
            send(parent, {self(), us})
          end,
          [:link | opts]
        )

      receive do
        {^pid, us} -> us / n
      end
    end

    sample.()
    Enum.map(1..runs, fn _ -> sample.() end) |> Enum.sort() |> Enum.at(div(runs, 2))
  end

  def run(fmt, n, heap) do
    members = [{_, bytes, _}] = members(fmt, n)
    time = fn f -> measure(f, n, heap, if(fmt == "xml", do: 3, else: 5)) end

    raw =
      case fmt do
        "tle" ->
          time.(fn ->
            :binary.split(bytes, "\n", [:global])
            |> Orbital.OrbitData.Tle.stream()
            |> Enum.each(fn {:ok, _} -> :ok end)
          end)

        "json" ->
          time.(fn -> {:ok, _} = Omm.decode_gp_json(bytes) end)

        _ ->
          time.(fn -> {:ok, _} = Omm.decode_all(bytes, profile: :gp_producer) end)
      end

    plain = if fmt == "json", do: time.(fn -> JSON.decode!(bytes) end)
    build = time.(fn -> build(members, n) end)
    IO.inspect({fmt, n, heap, plain, raw, build})
  end
end

case System.argv() do
  ["verify", n] -> GpBench.verify(String.to_integer(n))
  [fmt, n, heap] -> GpBench.run(fmt, String.to_integer(n), heap)
end
