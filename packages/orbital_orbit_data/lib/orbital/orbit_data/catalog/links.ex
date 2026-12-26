defmodule Orbital.OrbitData.Catalog.Links do
  @moduledoc """
  Caller-asserted, window-bound identity overlay. The snapshot is never rewritten.
  See the package README for the JSON Lines contract and conservative exclusion rules.
  Row and assertion indices are zero-based. Only accepted assertions are indexed.
  """
  alias Orbital.Artifact.{Dataset, Encoding}
  alias Orbital.Foundation.Epoch
  alias Orbital.OrbitData.Catalog
  alias Catalog.{Elements, Identity, Store}
  alias Catalog.Links.{Edges, Components}
  defstruct [:snapshot, :edges, :components, :window, :subject, :primary, :policy, :report, :lock]

  @doc "Resolve named JSON Lines members for one epoch or inclusive screening window."
  def build(%Catalog{} = s, [_ | _] = members, opts) when is_list(opts) do
    with true <- Keyword.keyword?(opts) and Enum.uniq(Keyword.keys(opts)) == Keyword.keys(opts),
         {:ok, o} <-
           Keyword.validate(opts, [
             :source,
             :version,
             :retrieved_at,
             :window,
             :primary,
             policy: %{},
             on_record_error: :fail
           ]),
         true <- o[:on_record_error] in [:fail, :exclude],
         {:ok, window} <- window(o[:window]),
         {:ok, subject} <- subject(s, o[:primary]),
         true <- policy?(o[:policy], subject),
         :ok <- validate_members(members),
         {:ok, dataset} <- dataset(members, o) do
      external = if subject == s.count, do: o[:primary]
      edges = Edges.read(s, Enum.sort(members), external)

      if edges.errors != [] and o[:on_record_error] == :fail do
        {:error, {:invalid_crosswalk, Enum.reverse(edges.errors)}}
      else
        c = Components.build(s, edges, window, subject, o[:primary], o[:policy])
        finish(s, edges, c, window, subject, o, dataset)
      end
    else
      {:error, r} when not is_list(r) -> {:error, r}
      _ -> {:error, :invalid_crosswalk_options}
    end
  end

  def build(_, _, _), do: {:error, :invalid_crosswalk}

  defp window(%Epoch{} = t), do: window({t, t})

  defp window({a, b}) do
    with {:ok, x} <- Epoch.convert(a, :tai),
         {:ok, y} <- Epoch.convert(b, :tai),
         true <- key(x) <= key(y) do
      {:ok, {key(x), key(y)}}
    else
      _ -> {:error, :invalid_window}
    end
  end

  defp window(_), do: {:error, :invalid_window}
  defp key(t), do: {t.seconds, t.femtoseconds}
  defp subject(_, nil), do: {:ok, nil}

  defp subject(s, id) do
    with {:ok, ^id} <- Identity.validate(id) do
      case Edges.rows(s, id) do
        [] -> {:ok, s.count}
        [i] -> if Store.id(s.store, i) == id, do: {:ok, i}, else: {:error, :invalid_primary}
        _ -> {:error, :invalid_primary}
      end
    else
      _ -> {:error, :invalid_primary}
    end
  end

  defp policy?(p, subject) when is_map(p) do
    ns = Map.get(p, "representatives", [])
    exclude = Map.get(p, "exclude_primary", false)

    Map.keys(p) -- ~w(exclude_primary representatives) == [] and is_boolean(exclude) and
      (not exclude or subject != nil) and is_list(ns) and Enum.uniq(ns) == ns and
      Enum.all?(ns, &Identity.namespace?/1)
  end

  defp policy?(_, _), do: false

  defp validate_members(members) do
    members
    |> Enum.with_index()
    |> Enum.reduce_while(MapSet.new(), fn {entry, i}, seen ->
      case entry do
        {name, bytes} when is_binary(name) and is_binary(bytes) ->
          if String.valid?(name) and Regex.match?(~r/\A[A-Za-z0-9._\/-]+\z/, name) and
               Enum.all?(String.split(name, "/"), &(&1 not in ["", ".", ".."])) and
               not MapSet.member?(seen, name) do
            {:cont, MapSet.put(seen, name)}
          else
            {:halt, {:error, {:invalid_member, i, :name}}}
          end

        _ ->
          {:halt, {:error, {:invalid_member, i, :entry}}}
      end
    end)
    |> case do
      {:error, _} = error -> error
      _ -> :ok
    end
  end

  defp dataset(members, o) do
    with true <- is_nil(o[:retrieved_at]) or is_struct(o[:retrieved_at], DateTime) do
      prov =
        if o[:retrieved_at],
          do: %{"retrieved_at" => DateTime.to_iso8601(o[:retrieved_at])},
          else: %{}

      fields = %{"kind" => "space_object_crosswalk", "source" => o[:source], "provenance" => prov}

      fields =
        if Keyword.has_key?(o, :version),
          do: Map.put(fields, "version", o[:version]),
          else: fields

      {:ok, Dataset.collection!(fields, members)}
    else
      _ -> {:error, :invalid_dataset}
    end
  rescue
    ArgumentError -> {:error, :invalid_dataset}
  end

  @doc false
  def finish(s, edges, c, window, subject, o, dataset) do
    report = %{
      "counts" => c.counts,
      "errors" => Enum.reverse(edges.errors),
      "accepted" => edges.count,
      "on_record_error" => to_string(o[:on_record_error]),
      "policy" => o[:policy],
      "activity_sha256" => Encoding.sha256_hex(c.activity),
      "components_sha256" => Encoding.sha256_hex([c.roots, c.flags])
    }

    selection = %{
      "contract_version" => "1",
      "catalog_ref" => s.lock["ref"],
      "catalog_selection_sha256" => Encoding.content_digest(s.lock["selection"]),
      "window_tai" => Encoding.canonical_json(Encoding.encode_value(window)),
      "primary" =>
        Encoding.canonical_json(if(o[:primary], do: Identity.json(o[:primary]), else: :null)),
      "policy_sha256" => Encoding.content_digest(o[:policy]),
      "report_sha256" => Encoding.content_digest(report),
      "rows_sha256" => Encoding.sha256_hex(c.selected)
    }

    lock = %{
      "role" => "space_object_crosswalk",
      "ref" => Dataset.ref(dataset),
      "selection" => Map.new(selection, fn {k, v} -> {k, IO.iodata_to_binary(v)} end),
      "dataset" => Dataset.to_map(dataset)
    }

    {:ok,
     %__MODULE__{
       snapshot: s,
       edges: edges,
       components: c,
       window: window,
       subject: subject,
       primary: o[:primary],
       policy: o[:policy],
       report: report,
       lock: lock
     }}
  end

  def replay(s, members, opts, expected) when is_map(expected) do
    with {:ok, l} <- build(s, members, opts) do
      if Map.take(l.lock, ~w(role ref selection)) == Map.take(expected, ~w(role ref selection)),
        do: {:ok, l},
        else: {:error, :crosswalk_lock_mismatch}
    end
  end

  def replay(_, _, _, _), do: {:error, :invalid_crosswalk_lock}

  @doc "Whether an instant is inside the interval bound by the overlay."
  def contains?(%{window: {lo, hi}}, t) do
    case Epoch.convert(t, :tai) do
      {:ok, x} -> lo <= key(x) and key(x) <= hi
      _ -> false
    end
  end

  def selection_binding(l), do: Map.put(l.lock["selection"], "crosswalk_ref", l.lock["ref"])
  def rows(l), do: for(<<i::32 <- l.components.selected>>, do: i)

  @doc "Selected block and aligned string IDs. An empty selection is not a clear screen."
  def screening(l, [_ | _] = epochs) do
    if Enum.all?(epochs, &contains?(l, &1)), do: gather(l), else: {:error, :outside_window}
  end

  def screening(_, _), do: {:error, :invalid_grid}

  defp gather(l) do
    case rows(l) do
      [] ->
        {:error, :empty_selection}

      rows ->
        ids =
          for i <- rows do
            {ns, v} = Store.id(l.snapshot.store, i)
            ns <> ":" <> to_string(v)
          end

        {:ok,
         %{
           elements: Elements.select(Catalog.elements(l.snapshot), rows),
           ids: ids,
           selection: selection_binding(l)
         }}
    end
  end

  defp located(l, i) do
    if i == l.snapshot.count do
      %{id: l.primary, external: true}
    else
      %{row: i, id: Store.id(l.snapshot.store, i), location: Store.location(l.snapshot.store, i)}
    end
  end

  @doc "Constant-time component identifier for a catalog row."
  def component_id(l, i) when is_integer(i) and i >= 0 and i < l.snapshot.count,
    do: Components.root_of(l.components, i)

  @doc "Expand a component's locations, safety reasons and accepted edge indices."
  def component(l, i) do
    r = component_id(l, i)
    c = l.components
    reasons = Components.reasons(c, r)

    %{
      id: r,
      safe: reasons == [],
      reasons: reasons,
      members: Enum.map(Components.members(c, r), &located(l, &1)),
      links: Components.indices(c, r)
    }
  end

  @doc """
  Stream located findings in source order, decoding only affected assertions.
  Conflicts and ambiguities include all active edges of the unsafe component.
  """
  def findings(l) do
    c = l.components

    0..(l.edges.count - 1)//1
    |> Stream.filter(fn i ->
      {a, b} = Edges.endpoints(l.edges, i)
      {activity, cycle} = Components.status(c, i)

      a < 0 or b < 0 or cycle or activity == :partial or
        (activity == :active and Components.reasons(c, Components.root_of(c, a)) != [])
    end)
    |> Stream.map(&link(l, &1))
  end

  @doc "Recover a source assertion, validity status and located endpoint findings."
  def link(l, i) do
    rec = Edges.record(l.edges, i)
    {activity, cycle} = Components.status(l.components, i)

    endpoints =
      Enum.zip_with(rec.assertion["ids"], Tuple.to_list(rec.endpoints), fn raw, row ->
        case row do
          -1 ->
            :dangling

          -2 ->
            {:multi_match, Enum.map(Edges.rows(l.snapshot, Edges.id(raw)), &located(l, &1))}

          _ ->
            r = Components.root_of(l.components, row)

            Map.merge(located(l, row), %{
              component: r,
              reasons: Components.reasons(l.components, r)
            })
        end
      end)

    Map.merge(rec, %{activity: activity, cycle: cycle, endpoints: endpoints})
  end

  @doc "Expand exclusions in snapshot order."
  def exclusions(l) do
    c = l.components

    for i <- 0..(l.snapshot.count - 1)//1,
        r = component_id(l, i),
        winner = Components.choice(c, r),
        winner == -2 or (winner >= 0 and winner != i) or
          (i == l.subject and l.policy["exclude_primary"] == true) do
      reason = if winner >= 0, do: {:representative, winner}, else: :primary
      Map.merge(located(l, i), %{component: r, reason: reason})
    end
  end
end
