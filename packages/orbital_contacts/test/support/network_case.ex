defmodule Orbital.Contacts.NetworkCase do
  @moduledoc false
  alias Orbital.Contacts.Network, as: N

  def input do
    File.stream!(Path.expand("../fixtures/network.txt", __DIR__))
    |> Stream.reject(&String.starts_with?(&1, "#"))
    |> Enum.map(&String.split/1)
    |> Enum.split_while(&(hd(&1) != "flow"))
  end

  def build({rows, requests}, lazy \\ true, policy \\ [], track \\ false) do
    links =
      for [id, kind, s, e, rate, light, back, delay, _] <- rows do
        <<a::binary-size(1), b::binary-size(1)>> = id
        [s, e, r, l, v, w] = Enum.map([s, e, rate, light, back, delay], &number/1)
        reverse = if v > 0, do: [{s, e, v, w}], else: []

        link =
          N.link(id, a, b, if(kind == "rf", do: :rf, else: :optical), [{s, e, r, l}], reverse)

        if lazy and kind == "deferred" do
          {_, _, _, _, x, y} = link

          {id, a, b, :optical, {<<s::float-native, e::float-native>>, r, v},
           fn [{^s, ^e}] = spans ->
             if track, do: Process.put(:spans, [{id, spans} | Process.get(:spans, [])])
             {x, y}
           end}
        else
          link
        end
      end

    fixed =
      for [id | rest] <- rows, List.last(rest) != "0", do: {String.first(id), String.last(id)}

    weights =
      Map.new(rows, fn [id | rest] -> {id, max(1, String.to_integer(List.last(rest)))} end)

    terminals = Map.new(~w(a b c d g), &{&1, %{optical: 1, rf: 3}})

    plan =
      N.assign(
        Enum.reverse(links),
        terminals,
        policy ++ [fixed: fixed, weights: weights, acquisition_s: 1]
      )

    flows =
      for ["flow", id, t, p, n, k, d, _, _] <- requests do
        %{
          id: id,
          source: "a",
          destinations: ["g"],
          release_s: number(t),
          priority: String.to_integer(p),
          bits: String.to_integer(n),
          bundle_bits: String.to_integer(k),
          deadline_s: number(d)
        }
      end

    {plan, flows}
  end

  def number(value), do: elem(Float.parse(value), 0)
end
