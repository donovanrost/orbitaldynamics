defmodule Orbital.OrbitData.Catalog.Store do
  @moduledoc false
  import Bitwise
  alias Orbital.Foundation.Epoch
  alias Orbital.OrbitData.Catalog.{Elements, Entry}

  # The member dictionary supplies both the format and the namespace.
  # Metadata is seven u32 values (member, record, SATCAT number or ID
  # length, designator length, classification length, set, revolution)
  # followed by a presence byte. Pool offsets use 64 bits so cumulative
  # text can exceed 4 GiB even when each individual field is small.
  # Adjacent byte offsets bound each row's strings, including the final name.
  defstruct members: {},
            data: <<>>,
            tai: <<>>,
            meta: <<>>,
            offsets: <<0::64>>,
            strings: <<>>,
            ephemerides: %{},
            extras: %{}

  @stride 29
  @nil32 0xFFFFFFFF

  def new(members) do
    table =
      for {name, _, d} <- members do
        ns = d.namespace || elem(d.primary, 0)
        {name, if(d.format == :gp_json, do: :omm, else: d.format), ns}
      end

    %__MODULE__{members: List.to_tuple(table)}
  end

  def append(store, entry, member, row) do
    {data, overflow} = Elements.append(store.data, entry.orbit)

    {designator, name, class, set, rev, extras} =
      case entry.orbit do
        {:sgp4, e} ->
          {e.international_designator, e.object_name, e.classification, e.element_set_number,
           e.revolution_number, overflow}

        {kind, state} ->
          alias_value =
            case entry.aliases do
              [] -> nil
              [{_, s}] -> s
            end

          {alias_value, nil, "", nil, nil, if(kind == :state, do: %{state: state}, else: %{})}
      end

    store =
      case entry.orbit do
        {:ephemeris, e} -> %{store | ephemerides: Map.put(store.ephemerides, row, e)}
        _ -> store
      end

    extras = wide(extras, :element_set_number, set) |> wide(:revolution_number, rev)

    extras =
      if entry.covariance == :absent,
        do: extras,
        else: Map.put(extras, :covariance, entry.covariance)

    sparse = if map_size(extras) == 0, do: store.extras, else: Map.put(store.extras, row, extras)
    {_, id} = entry.id
    {code, text} = if is_integer(id), do: {id, ""}, else: {byte_size(id), id}
    flags = flag(name, 1) + flag(designator, 2) + if(entry.aliases == [], do: 0, else: 4)
    des = designator || ""

    strings =
      <<store.strings::binary, text::binary, des::binary, class::binary, name || ""::binary>>

    epoch = entry.tai_epoch

    if entry.record > @nil32 or member > @nil32 or code > @nil32 or byte_size(des) > @nil32 or
         byte_size(class) > @nil32 do
      raise ArgumentError,
            "catalog record, member index or field length exceeds unsigned 32-bit range"
    end

    %{
      store
      | data: data,
        extras: sparse,
        strings: strings,
        tai: <<store.tai::binary, epoch.seconds::signed-64, epoch.femtoseconds::64>>,
        offsets: <<store.offsets::binary, byte_size(strings)::64>>,
        meta:
          <<store.meta::binary, member::32, entry.record::32, code::32, byte_size(des)::32,
            byte_size(class)::32, set || @nil32::32, rev || @nil32::32, flags>>
    }
  end

  defp flag(nil, _), do: 0
  defp flag(_, bit), do: bit
  defp wide(map, _, nil), do: map
  defp wide(map, _, n) when n in 0..0xFFFFFFFE, do: map
  defp wide(map, k, n), do: Map.put(map, k, n)

  defp tai(store, row) do
    pos = row * 16
    <<_::binary-size(^pos), s::signed-64, fs::64, _::binary>> = store.tai
    %Epoch{scale: :tai, seconds: s, femtoseconds: fs}
  end

  def location(store, row) do
    pos = row * @stride
    <<_::binary-size(^pos), member::32, record::32, _::binary>> = store.meta
    %{"member" => elem(elem(store.members, member), 0), "record" => record}
  end

  def id(store, row) do
    pos = row * @stride
    <<_::binary-size(^pos), member::32, _::32, code::32, _::binary>> = store.meta
    ns = elem(elem(store.members, member), 2)
    if ns == "SATCAT", do: {ns, code}, else: {ns, string(store, offset(store, row), code)}
  end

  def alias_id(store, row) do
    pos = row * @stride
    <<_::binary-size(^pos), member::32, _::32, code::32, len::32, _::binary>> = store.meta

    start =
      offset(store, row) + if(elem(elem(store.members, member), 2) == "SATCAT", do: 0, else: code)

    {"COSPAR", string(store, start, len)}
  end

  defp offset(store, row) do
    pos = row * 8
    <<_::binary-size(^pos), start::64, _::binary>> = store.offsets
    start
  end

  # binary_part already copies short fields to heap binaries on the BEAM.
  # Detach longer values so one entry cannot keep the whole pool alive.
  defp string(store, start, n) when n <= 64, do: binary_part(store.strings, start, n)
  defp string(store, start, n), do: :binary.copy(binary_part(store.strings, start, n))

  @doc false
  def write_row(store, row, encode) do
    pos = row * @stride

    <<_::binary-size(^pos), member::32, _::32, code::32, d::32, c::32, set::32, rev::32, flags,
      _::binary>> = store.meta

    if :binary.at(store.data, row * 96 + 93) == 1 do
      start =
        offset(store, row) +
          if(elem(elem(store.members, member), 2) == "SATCAT", do: 0, else: code)

      designator = if (flags &&& 2) != 0, do: string(store, start, d)

      name =
        if (flags &&& 1) != 0,
          do: string(store, start + d + c, offset(store, row + 1) - start - d - c)

      {values, s, fs} =
        Elements.unpack(
          store.data,
          row,
          name,
          designator,
          string(store, start + d, c),
          if(set != @nil32, do: set),
          if(rev != @nil32, do: rev)
        )

      # Restore even integers too large for binary64 (flag 11) before checking
      # the destination's field bounds. Never emit the projected placeholder.
      values =
        case store.extras do
          %{^row => extra} -> Map.merge(values, Map.delete(extra, :covariance))
          _ -> values
        end

      encode.(values, s, fs)
    else
      {:error,
       %Orbital.OrbitData.EncodeError{
         field: :orbit,
         reason: :unsupported_orbit,
         value: elem(elem(store.members, member), 1)
       }}
    end
  end

  def entry(store, row) do
    pos = row * @stride

    <<_::binary-size(^pos), member::32, record::32, code::32, d::32, c::32, set::32, rev::32,
      flags, _::binary>> = store.meta

    {member, format, ns} = elem(store.members, member)
    start = offset(store, row)

    {value, start} =
      if ns == "SATCAT", do: {code, start}, else: {string(store, start, code), start + code}

    designator = if (flags &&& 2) != 0, do: string(store, start, d)
    aliases = if (flags &&& 4) == 0, do: [], else: [{"COSPAR", designator}]
    extras = Map.get(store.extras, row, %{})

    orbit =
      case extras do
        _ when format == :oem ->
          {:ephemeris, Map.fetch!(store.ephemerides, row)}

        %{state: state} ->
          {:state, state}

        _ ->
          name =
            if (flags &&& 1) != 0,
              do: string(store, start + d + c, offset(store, row + 1) - start - d - c)

          e =
            Elements.read(
              store.data,
              row,
              name,
              designator,
              string(store, start + d, c),
              if(set != @nil32, do: set),
              if(rev != @nil32, do: rev)
            )

          if map_size(extras) == 0,
            do: {:sgp4, e},
            else: {:sgp4, Map.merge(e, Map.delete(extras, :covariance))}
      end

    %Entry{
      id: {ns, value},
      aliases: aliases,
      member: member,
      record: record,
      format: format,
      orbit: orbit,
      tai_epoch: tai(store, row),
      covariance: Map.get(extras, :covariance, :absent)
    }
  end
end
