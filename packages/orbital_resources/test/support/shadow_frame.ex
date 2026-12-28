defmodule Orbital.Resources.ShadowFrame do
  @moduledoc false
  import Orbital.Resources.ShadowStudy
  import Bitwise

  defp bool(true), do: 1
  defp bool(false), do: 0
  defp pad(x, n), do: <<x::binary, 0::size((n - byte_size(x)) * 8)>>
  defp words(xs), do: for(x <- xs, into: <<>>, do: <<x::little-64>>)
  defp fields(map, keys), do: words(Enum.map(keys, &Map.fetch!(map, &1)))

  defp value(_, nil), do: 0

  defp value("approval", [status, approval]),
    do: bool(status == "approved") + 2 * bool(approval == "approved")

  defp value("mode", mode), do: bool(mode == "nominal")

  defp value("conditions", condition),
    do: Map.fetch!(%{"clear" => 0, "blocked" => 1, "review_required" => 2}, condition)

  defp value(_, [lo, _]), do: lo
  defp value(_, x) when is_boolean(x), do: bool(x)
  defp value(_, x), do: x

  def encode(row), do: frame(Map.take(row, ~w(grant params envelope view samples)))

  defp frame(%{"grant" => g, "params" => p, "envelope" => e, "view" => v, "samples" => s}) do
    slot = e["slot"]

    status =
      Map.fetch!(
        %{
          "verified" => 0,
          "lost" => 1,
          "torn" => 2,
          "corrupt" => 3,
          "rollback" => 0,
          "mismatch" => 0
        },
        slot
      )

    ids = [
      g["id"],
      g["spacecraft"],
      g["activity"],
      g["payload"],
      g["target"],
      "sat",
      "camera",
      g["id"]
    ]

    digests = [g["digest"], g["table"], p["digest"], g["digest"]]
    lengths = Enum.map(ids ++ digests, &byte_size/1)
    seq = g["sequence"] + bool(slot == "mismatch")
    model = bool(g["model"] == "tier_1_declared_activity_resource_state_trace")

    data = [
      <<"SHDW", 2, e["count"], 1032::little-16>>,
      lengths,
      <<0::96>>,
      Enum.map(Enum.take(ids, 7), &pad(&1, 16)),
      Enum.map(Enum.take(digests, 3), &pad(&1, 32)),
      pad(List.last(ids), 16),
      pad(List.last(digests), 32),
      words([seq, e["generation"]]),
      [
        bool(e["consumed"]),
        status,
        bool(e["integrity"]),
        bool(v["now"] != nil),
        bool(g["single_use"]),
        bool(g["type"] == "observe"),
        model,
        1
      ],
      words([e["generation"] + bool(slot == "rollback")]),
      fields(
        g,
        ~w(sequence issued not_before start end expiry duration energy data battery_reserve free_reserve width pointing drain fill)
      ),
      fields(p, ~w(battery_capacity capacity battery_floor free_floor width pointing drain fill)),
      words((v["now"] || [0, 0]) ++ [v["horizon"]]),
      for(m <- [g, p], do: words(List.duplicate(m["age"], 9))),
      for(
        k <- channels(),
        do:
          words([
            s[k],
            s[k],
            0xFFFFFFFFFFFFFFFF,
            if(k == "pointing", do: v["error"], else: value(k, v[k]))
          ])
      ),
      words(for k <- ~w(battery recorder pointing), do: List.last(v[k] || [0])),
      for(k <- channels(), do: 2 * bool(v[k] != nil)),
      List.duplicate(2, 9),
      [g["profile"], g["schema"], 1, p["revision"], 0, 0],
      words([v["speed"], v["growth"], g["tracking"]])
    ]

    <<_::binary-size(1032)>> = IO.iodata_to_binary(data)
  end

  def expected(c) do
    g = c["grant"]
    e = c["envelope"]
    outcome = rank(c["shadow"])

    mask =
      Enum.reduce(c["reasons"], 0, fn reason, acc ->
        acc ||| 1 <<< Enum.find_index(codes(), &(&1 == reason))
      end)

    deadline = if outcome == 1, do: min(g["end"], g["expiry"]) - g["duration"], else: 0

    slot =
      if e["count"] > 1 do
        <<0::544>>
      else
        id = g["id"]
        digest = g["digest"]
        seq = g["sequence"] + bool(e["slot"] == "mismatch")
        gen = e["generation"] + bool(outcome == 2)

        <<1, byte_size(id), byte_size(digest), pad(id, 16)::binary, pad(digest, 32)::binary,
          seq::little-64, gen::little-64, bool(e["consumed"] or outcome == 2)>>
      end

    <<outcome, mask::little-32, bool(outcome == 1), deadline::little-64, slot::binary>>
  end

  def record(c), do: <<pad(c["id"], 32)::binary, encode(c)::binary, expected(c)::binary>>
end
