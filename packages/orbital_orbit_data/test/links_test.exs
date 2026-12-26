defmodule Orbital.OrbitData.Catalog.LinksTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Encoding
  alias Orbital.OrbitData.Catalog
  alias Catalog.{Links, Identity, Elements}
  alias Orbital.Foundation.Epoch
  @a {"SATCAT", 100_000}
  @b {"SATCAT", 123_456_789}
  @c {"EXAMPLE", "00017"}
  @ext {"OWNER", "A"}
  @alias {"COSPAR", "2020-001A"}

  setup do
    {:ok, s} = Catalog.bundled()
    {:ok, t} = Orbital.Ccsds.Epoch.to_tai("2024-01-01T00:00:00Z")
    %{s: s, t: t}
  end

  defp line(a, b, valid \\ %{}) do
    JSON.encode!(%{
      "ids" => Enum.map([a, b], &Identity.json/1),
      "asserted_by" => "analyst",
      "source" => "release",
      "asserted_on" => "2024-01-01",
      "valid" => valid
    })
  end

  defp build(%{s: s, t: t}, lines, opts \\ []) do
    {:ok, l} =
      Links.build(
        s,
        [{"cross", Enum.join(lines, "\n")}],
        Keyword.merge([source: "test", window: t], opts)
      )

    l
  end

  test "unchanged catalog bytes; exact provenance and policy replay", %{s: s, t: t} do
    assert Encoding.content_digest(s.report) ==
             "43883ce94200d3cab0f87b7e504d4b673d0b7f32aa8379e5852a8ac503a47a44"

    assert Encoding.content_digest(s.lock) ==
             "10349887052a00dc59f7ad0e88ab392ce8ddabaaed6e0be2ff9ea0c0ff256be8"

    bytes = line(@a, @c)
    opts = [source: "test", window: t, primary: @a]
    input = [{"x", bytes}]
    {:ok, l} = Links.build(s, input, opts)
    assert Links.rows(l) == [0, 1, 2]
    assert Links.link(l, 0).assertion == JSON.decode!(bytes)
    assert Enum.all?(Links.selection_binding(l), fn {_, v} -> is_binary(v) end)
    assert {:ok, _} = Links.replay(s, input, opts, l.lock)

    for {cat, m, o} <- [
          {s, [{"x", bytes <> "\n"}], opts},
          {s, input, Keyword.put(opts, :window, Epoch.add(t, 1))},
          {s, input, Keyword.put(opts, :primary, @b)},
          {s, input, Keyword.put(opts, :policy, %{"representatives" => ["NONE"]})},
          {put_in(s.lock["selection"]["contract_version"], "2"), input, opts}
        ] do
      assert {:error, :crosswalk_lock_mismatch} = Links.replay(cat, m, o, l.lock)
    end
  end

  test "direct, transitive and fan-out conflicts never select a winner", ctx do
    opts = [primary: @ext, policy: %{"representatives" => ["SATCAT"], "exclude_primary" => true}]

    for {lines, reasons} <- [
          {[line(@a, @b)], [:conflicting]},
          {[line(@a, @c), line(@c, @ext), line(@ext, @b)], [:conflicting]},
          {[line(@c, @a), line(@b, @c)], [:conflicting, :ambiguous]}
        ] do
      l = build(ctx, lines, opts)
      assert Links.rows(l) == [0, 1, 2]
      assert Links.component(l, 0).reasons == reasons
      assert Links.component(l, 0).links == Enum.to_list(0..(length(lines) - 1))
    end

    l = build(ctx, [line(@a, @b)], Keyword.put(opts, :primary, @a))
    assert Links.rows(l) == [1, 2]
  end

  test "external primary, informative cycles, namespaced representatives and located exclusions",
       ctx do
    lines = [
      line(@ext, @a),
      line(@a, @c),
      line(@c, @ext),
      line(@a, @a),
      line(@c, @a),
      line(@a, @c)
    ]

    l = build(ctx, lines, primary: @ext, policy: %{"exclude_primary" => true})
    assert Links.rows(l) == [1]

    assert [%{row: 0, reason: :primary}, %{row: 2, location: %{"member" => "state.opm"}}] =
             Links.exclusions(l)

    assert Enum.map(Links.findings(l), & &1.index) == [2, 3, 4, 5]
    assert Links.component(l, 0).safe
    assert Enum.map(0..5, &Links.link(l, &1).cycle) == [false, false, true, true, true, true]
    assert %{endpoints: [%{external: true}, %{row: 0}]} = Links.link(l, 0)
    assert {:ok, %{ids: ["SATCAT:123456789"]}} = Links.screening(l, [ctx.t])

    assert Links.rows(build(ctx, lines, primary: @ext, policy: %{"representatives" => ["OTHER"]})) ==
             [0, 1, 2]

    r = build(ctx, lines, primary: @ext, policy: %{"representatives" => ["EXAMPLE", "SATCAT"]})
    assert Links.rows(r) == [1, 2]
    assert [%{reason: {:representative, 2}}] = Links.exclusions(r)
  end

  test "dangling identifiers do not join components, aliases resolve exactly", ctx do
    l = build(ctx, [line(@alias, @ext), line(@ext, @c)])
    assert %{endpoints: [%{id: @a}, :dangling]} = Links.link(l, 0)
    assert Links.component(l, 0).links == []

    assert {:error, :invalid_primary} =
             Links.build(ctx.s, [{"x", ""}], source: "t", window: ctx.t, primary: @alias)
  end

  test "multi-match taints candidates and counterpart component", ctx do
    tle = File.read!("priv/catalog/alpha.tle")
    opm = File.read!("priv/catalog/state.opm")

    {:ok, s} =
      Catalog.ingest(
        [
          {"a", tle, %{format: :tle, namespace: "SATCAT"}},
          {"b", tle, %{format: :tle, namespace: "B"}},
          {"c", opm, %{format: :opm, primary: @c}}
        ],
        source: "t"
      )

    l =
      build(%{ctx | s: s}, [line(@alias, @c), line(@ext, @c)],
        primary: @ext,
        policy: %{"exclude_primary" => true}
      )

    assert Links.rows(l) == [0, 1, 2]
    assert %{endpoints: [{:multi_match, [%{row: 0}, %{row: 1}]}, %{row: 2}]} = Links.link(l, 0)
    for i <- 0..2, do: assert(Links.component(l, i).reasons == [:multi_match])
  end

  test "inclusive endpoints, partial fences and inactive links", ctx do
    lines = [
      line(@a, @c, %{"from" => "2024-01-01T00:00:00Z", "until" => "2024-01-01T00:00:01Z"}),
      line(@b, @c, %{"until" => "2024-01-01T00:00:00.999999999999999Z"}),
      line(@b, @a, %{"from" => "2024-01-01T00:00:01.000000000000001Z"})
    ]

    opts = [
      window: {ctx.t, Epoch.add(ctx.t, 1)},
      primary: @a,
      policy: %{"exclude_primary" => true}
    ]

    l = build(ctx, lines, opts)
    assert Links.rows(l) == [1, 2]
    assert Enum.map(0..2, &Links.link(l, &1).activity) == [:active, :partial, :inactive]
    assert Links.component(l, 0).reasons == [:partial]
    assert Links.rows(build(ctx, lines, Keyword.put(opts, :window, Epoch.add(ctx.t, 1)))) == [1]
  end

  test "strict decoding, deterministic member and original record locations", ctx do
    good = line(@a, @c)

    invalid = [
      String.replace(good, "2024-01-01", "2023-02-29"),
      "",
      String.replace(good, "\"namespace\":", "\"namespace\":1,\"namespace\":"),
      good <> " {}",
      line(@a, @c, %{"until" => "bad"})
    ]

    members = [{"z", good}, {"a", Enum.join(invalid ++ [good, ""], "\n")}]
    opts = [source: "t", window: ctx.t]

    assert {:error, {:invalid_member, 1, :name}} =
             Links.build(ctx.s, [{"a", good}, {"a", good}], opts)

    assert {:error, {:invalid_member, 0, :entry}} = Links.build(ctx.s, [{"a", 123}], opts)

    assert {:error, :invalid_window} =
             Links.build(ctx.s, members, Keyword.put(opts, :window, {Epoch.add(ctx.t, 1), ctx.t}))

    assert {:error, {:invalid_crosswalk, errors}} = Links.build(ctx.s, members, opts)
    assert Enum.map(errors, & &1["line"]) == [1, 2, 3, 4, 5]
    {:ok, l} = Links.build(ctx.s, members, [on_record_error: :exclude] ++ opts)
    assert %{member: "a", record: 5} = Links.link(l, 0)
    assert %{member: "z", record: 0, cycle: true} = Links.link(l, 1)

    for policy <- [
          %{"exclude_primary" => true},
          %{"unknown" => 1},
          %{"representatives" => ["A", "A"]}
        ] do
      assert {:error, :invalid_crosswalk_options} =
               Links.build(ctx.s, members, [policy: policy] ++ opts)
    end

    for rows <- [[2, 1], [0, 0], [-1], [3]],
        do: assert_raise(ArgumentError, fn -> Elements.select(Catalog.elements(ctx.s), rows) end)
  end
end
