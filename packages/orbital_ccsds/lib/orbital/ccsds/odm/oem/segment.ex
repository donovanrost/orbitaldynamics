defmodule Orbital.Ccsds.Oem.Segment do
  @moduledoc "An OEM metadata block and its indexed native-unit histories."
  alias Orbital.Ccsds.{Oem.Builder, Oem.History, Covariance, ParseError}
  defstruct [:metadata, :states, :covariances, comments: %{}]

  @doc "Pack a nonempty enumerable of PV or PVA tuples and optional covariance matrices."
  def new!(metadata, rows, covariances \\ [], comments \\ %{}) do
    builder =
      Builder.metadata(
        %Builder{sink: fn {_, _, batch}, a -> [batch | a] end, acc: []},
        metadata,
        nil
      )

    states =
      Enum.reduce(rows, builder, fn
        row, b when is_tuple(row) and tuple_size(row) in [7, 10] ->
          [tag | values] = Tuple.to_list(row)
          Builder.sample(b, tag, values, nil)

        _, _ ->
          ParseError.fail(:invalid_row, nil, "stateVector")
      end)
      |> Builder.flush(:states)

    unless states.seen, do: ParseError.fail(:missing_keyword, nil, "stateVector")

    covs =
      Enum.reduce(covariances, builder, fn
        %Covariance{values: v} = c, b when is_tuple(v) and tuple_size(v) == 21 ->
          Builder.covariance(b, c, Tuple.to_list(v))

        _, _ ->
          ParseError.fail(:invalid_row, nil, "covarianceMatrix")
      end)
      |> Builder.flush(:covariances)

    %__MODULE__{
      metadata: metadata,
      comments: comments,
      states: History.new(:states, metadata, states.acc),
      covariances: History.new(:covariances, metadata, covs.acc)
    }
  rescue
    ArgumentError -> ParseError.fail(:invalid_number, nil, "stateVector")
  end
end
