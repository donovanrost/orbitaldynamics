defmodule Orbital.Ccsds.Cdm.Covariance do
  @moduledoc """
  CDM covariance in the native metre-based units. Lower triangles are packed by
  rows. The sigma representation contains the three dispersions and then the
  three corresponding eigenvectors in wire order.
  """
  defstruct [:frame, :kind, :values]
end

defmodule Orbital.Ccsds.Cdm.Object do
  @moduledoc "One object's metadata, OD and physical inputs, Cartesian state (km, km/s), and covariance at TCA."
  defstruct [
    :metadata,
    :od,
    :additional,
    :state,
    :covariance,
    :alt_covariance,
    :covariance_metadata,
    :comments
  ]
end

defmodule Orbital.Ccsds.Cdm do
  @moduledoc """
  Conjunction Data Message reader for CCSDS 508.0-B-1 (TC2) and the pinned
  508.0-P-1.1 draft. Keyword maps retain CCSDS names and table units.
  `objects` is the ordered pair {OBJECT1, OBJECT2}. COLLISION_PROBABILITY is
  a float, or an ordered tuple when the draft message supplies COLLISION_PERCENTILE.
  """
  alias Orbital.Ccsds.{Epoch, Frame, ParseError}
  alias Orbital.Ccsds.Cdm.{Kvn, Xml, Covariance}

  defstruct [
    :header,
    :relative,
    :objects,
    relative_comments: [],
    user_defined: [],
    user_comments: []
  ]

  def decode(bytes, _opts \\ []) do
    bytes = String.trim_leading(bytes, "\uFEFF")

    msg =
      if String.starts_with?(String.trim_leading(bytes), "<"),
        do: Orbital.Ccsds.Ndm.Xml.decode(bytes, false, %{"cdm" => {:cdm, Xml}}),
        else: Kvn.decode(bytes)

    {:ok, msg}
  rescue
    e in ParseError -> {:error, e}
  end

  def tca(%__MODULE__{relative: r}), do: Epoch.to_epoch(r["TCA"], "UTC")

  def relative_position(%__MODULE__{relative: r}),
    do: triple(r, ~w(RELATIVE_POSITION_R RELATIVE_POSITION_T RELATIVE_POSITION_N))

  def relative_velocity(%__MODULE__{relative: r}),
    do: triple(r, ~w(RELATIVE_VELOCITY_R RELATIVE_VELOCITY_T RELATIVE_VELOCITY_N))

  defp triple(r, [a, b, c]), do: if(r[a] && r[b] && r[c], do: {r[a], r[b], r[c]})

  def frame(%Orbital.Ccsds.Cdm.Object{metadata: m}),
    do: Frame.resolve(m["REF_FRAME"], Map.get(m, "ORBIT_CENTER", "EARTH"))

  for {size, n} <- [{21, 6}, {28, 7}, {36, 8}, {45, 9}] do
    def covariance_dimension(%Covariance{kind: :lower_triangular, values: v})
        when tuple_size(v) == unquote(size), do: unquote(n)
  end

  def covariance_dimension(%Covariance{kind: :sigma_eigenvectors}), do: 3
end
