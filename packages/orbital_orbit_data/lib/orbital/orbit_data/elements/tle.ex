defmodule Orbital.OrbitData.Tle do
  @moduledoc """
  Reads and writes fixed-column two- and three-line general perturbations element sets.
  The optional name line may start with `0 `. Source positions count physical
  lines, including comments and blanks. A stream consumes an enumerable of
  individual lines, such as `File.stream!(path)`.

  Checksums and trailing columns are strict by default. With
  `checksum: :record`, missing or stale checksum digits appear in diagnostics.
  Set `trailing: :keep` for Vallado verification records with run parameters
  beyond column 69. The record retains the original data lines (without line
  terminators), epoch token, line numbers and nonblank suffixes.

  Ephemeris types blank, 0 and 2 identify supported GP inputs. Other codes
  have conflicting historical meanings or require different theory parameters.
  """

  alias Orbital.OrbitData.{Sgp4Elements, Tle.ParseError}
  alias Orbital.Foundation.Epoch

  defmodule ParseError do
    @moduledoc "A format violation with one-based physical line and inclusive byte columns."
    defstruct [:line, :columns, :field, :reason]
  end

  defstruct [:elements, :line1, :line2, :line_numbers, :epoch_token, :trailing, :diagnostics]

  @doc "Writes one LF-terminated element set. See the package README for field grids and policies."
  def encode(elements, opts \\ []),
    do: __MODULE__.Writer.encode(elements, __MODULE__.Writer.options(opts))

  @doc "Writes ordered sets in chunks to a collectable. The report includes its final output."
  def encode_many(elements, target, opts \\ []) do
    {policy, opts} = Keyword.pop(opts, :on_row_error, :halt)
    config = __MODULE__.Writer.options(opts)

    Orbital.OrbitData.ElementBatch.write(
      elements,
      target,
      policy,
      &__MODULE__.Writer.encode(&1, config),
      & &1.catalog_number
    )
  end

  @doc "Decodes exactly one element set from text or a list of physical lines."
  def decode(source, opts \\ []) when is_binary(source) or is_list(source) do
    decode_lines(lines(source), opts)
  end

  # Single-record feeds commonly supply a plain pair without a name or BOM.
  defp decode_lines(["1 " <> _ = first, "2 " <> _ = second], []) do
    parse(nil, clean(first, 1), 1, clean(second, 2), 2, :verify, :reject)
  end

  defp decode_lines(lines, opts) do
    case lines |> stream(opts) |> Enum.take(2) do
      [result] -> result
      [] -> error(1, 1..1, :record, :missing_record)
      [_, {:ok, record}] -> error(elem(record.line_numbers, 0), 1..1, :record, :multiple_objects)
      [_, {:error, err}] -> error(err.line, 1..1, :record, :multiple_objects)
    end
  end

  @doc "Eagerly returns the result for each record."
  def decode_many(source, opts \\ []), do: source |> lines() |> stream(opts) |> Enum.to_list()

  defp lines(source) when is_binary(source), do: :binary.split(source, "\n", [:global])
  defp lines(source), do: source

  @doc "Lazily decodes physical lines, recovering at the next record after a malformed pair."
  def stream(lines, opts \\ []) do
    opts = Keyword.validate!(opts, checksum: :verify, trailing: :reject)
    checksum = Keyword.fetch!(opts, :checksum)
    trailing = Keyword.fetch!(opts, :trailing)

    unless checksum in [:verify, :record] and trailing in [:keep, :reject],
      do: raise(ArgumentError, "invalid checksum or trailing policy")

    lines
    |> Stream.with_index(1)
    |> Stream.chunk_while(
      nil,
      fn {raw, n}, pending ->
        line = clean(raw, n)

        cond do
          line == :invalid -> {:cont, error(n, 1..1, :record, :invalid_line), nil}
          skipped?(line) -> {:cont, pending}
          true -> consume(line, n, pending, checksum, trailing)
        end
      end,
      fn
        nil -> {:cont, nil}
        pending -> {:cont, incomplete(pending), nil}
      end
    )
  end

  defp clean(<<0xEF, 0xBB, 0xBF, rest::binary>>, 1), do: clean(rest, 0)

  defp clean(raw, _) when is_binary(raw),
    do: raw |> String.trim_trailing("\n") |> String.trim_trailing("\r")

  defp clean(_, _), do: :invalid
  defp skipped?(<<"#", _::binary>>), do: true
  defp skipped?(<<s, rest::binary>>) when s in [32, 9], do: skipped?(rest)
  defp skipped?(""), do: true
  defp skipped?(_), do: false

  # Recognize full-width data lines even if the separator in column 2 is damaged.
  defguardp data_line(line, digit)
            when byte_size(line) >= 2 and
                   :erlang.binary_part(line, 0, 1) == <<digit>> and
                   (:erlang.binary_part(line, 1, 1) == " " or byte_size(line) >= 68)

  defp consume(line, n, {:name, name, _}, _, _) when data_line(line, ?1),
    do: {:cont, {:first, name, line, n}}

  defp consume(line, n, nil, _, _) when data_line(line, ?1), do: {:cont, {:first, nil, line, n}}

  defp consume(line, n, pending, _, _) when data_line(line, ?1),
    do: {:cont, incomplete(pending), {:first, nil, line, n}}

  defp consume(line, n, {:first, name, first, at}, checksum, trailing) when data_line(line, ?2),
    do: {:cont, parse(name, first, at, line, n, checksum, trailing), nil}

  defp consume("2 " <> _, n, _, _, _), do: {:cont, error(n, 1..2, :line1, :missing_line), nil}
  defp consume(line, n, nil, _, _), do: {:cont, {:name, name(line), n}}
  defp consume(line, n, pending, _, _), do: {:cont, incomplete(pending), {:name, name(line), n}}
  defp name("0 " <> name), do: String.trim(name)
  defp name(name), do: String.trim(name)
  defp incomplete({:first, _, _, n}), do: error(n, 1..2, :line2, :missing_line)
  defp incomplete({:name, _, n}), do: error(n, 1..2, :line1, :missing_line)

  @origin :calendar.date_to_gregorian_days({2000, 1, 1})

  defp parse(name, first, a, second, b, checksum, trailing) do
    ensure_width(first, a)
    ensure_width(second, b)
    id = field(first, 3, 7)
    number = catalog(id, a)
    if catalog(field(second, 3, 7), b) != number, do: fail(b, 3..7, :catalog_number, :mismatch)
    {da, ta} = trailer(first, a, checksum, trailing)
    {db, tb} = trailer(second, b, checksum, trailing)
    separators(first, a, [2, 9, 18, 33, 44, 53, 62, 64])
    separators(second, b, [2, 8, 17, 26, 34, 43, 52])
    type = optional_uint(first, a, 63..63, :ephemeris_type) || 0
    unless type in [0, 2], do: fail(a, 63..63, :ephemeris_type, :unsupported_ephemeris_type)
    classification = field(first, 8, 8)
    unless classification in ["U", "C", "S"], do: fail(a, 8..8, :classification, :invalid_value)

    elements = %Sgp4Elements{
      catalog_number: number,
      object_name: name,
      international_designator: designator(first, a),
      epoch: epoch(first, a),
      classification: classification,
      ephemeris_type: type,
      element_set_number: optional_uint(first, a, 65..68, :element_set_number),
      revolution_number: uint(second, b, 64..68, :revolution_number),
      inclination_deg: angle(second, b, 9..16, :inclination_deg, 180),
      raan_deg: angle(second, b, 18..25, :raan_deg, 360),
      argument_of_perigee_deg: angle(second, b, 35..42, :argument_of_perigee_deg, 360),
      mean_anomaly_deg: angle(second, b, 44..51, :mean_anomaly_deg, 360),
      eccentricity: digits(unpad(field(second, 27, 33)), b, 27..33, :eccentricity) / 10_000_000,
      mean_motion_rev_per_day: motion(second, b),
      bstar: compact(first, a, 54..61, :bstar),
      mean_motion_dot_over_2: derivative(first, a),
      mean_motion_ddot_over_6: compact(first, a, 45..52, :mean_motion_ddot_over_6)
    }

    {:ok,
     %__MODULE__{
       elements: elements,
       line1: first,
       line2: second,
       line_numbers: {a, b},
       epoch_token: field(first, 19, 32),
       diagnostics: da ++ db,
       trailing: {ta, tb}
     }}
  catch
    {:error, %ParseError{}} = err -> err
  end

  defp ensure_width(line, n) when byte_size(line) < 68,
    do: fail(n, (byte_size(line) + 1)..68, :line, :short_line)

  defp ensure_width(_, _), do: :ok

  defp error(line, cols, field, reason),
    do: {:error, %ParseError{line: line, columns: cols, field: field, reason: reason}}

  defp fail(line, cols, field, reason),
    do: throw(error(line, cols, field, reason))

  defp field(line, first, last), do: binary_part(line, first - 1, last - first + 1)

  defp separators(line, n, columns),
    do:
      Enum.each(columns, fn c ->
        if :binary.at(line, c - 1) != 32, do: fail(n, c..c, :separator, :expected_space)
      end)

  defp trailer(<<body::binary-size(68), tail::binary>>, n, policy, trailing) do
    expected = checksum(body)

    {digit, suffix} =
      case tail do
        "" -> {nil, ""}
        <<32, rest::binary>> -> {nil, rest}
        <<d, rest::binary>> when d in ?0..?9 -> {d - ?0, rest}
        _ -> fail(n, 69..69, :checksum, :invalid_digit)
      end

    diagnostic =
      cond do
        digit == expected ->
          []

        policy == :verify ->
          fail(
            n,
            69..69,
            :checksum,
            if(is_nil(digit), do: :missing_checksum, else: :checksum_mismatch)
          )

        digit == nil ->
          [{:missing_checksum, n}]

        true ->
          [{:checksum_mismatch, n, expected, digit}]
      end

    cond do
      String.trim(suffix) == "" -> {diagnostic, nil}
      trailing == :keep -> {diagnostic, suffix}
      true -> fail(n, 70..(69 + byte_size(suffix)), :trailing, :unexpected_text)
    end
  end

  @doc false
  def checksum(body), do: rem(sum(body, 0), 10)

  # A checksum always spans 68 bytes. Consume four columns at a time.
  @weights List.to_tuple(
             for c <- 0..255,
                 do:
                   (cond do
                      c in ?0..?9 -> c - ?0
                      c == ?- -> 1
                      true -> 0
                    end)
           )
  defp sum(<<>>, acc), do: acc

  defp sum(<<a, b, c, d, rest::binary>>, acc),
    do:
      sum(
        rest,
        acc + elem(@weights, a) + elem(@weights, b) + elem(@weights, c) + elem(@weights, d)
      )

  defp catalog(<<letter, rest::binary>>, n) when letter in ?A..?Z and letter not in [?I, ?O] do
    {offset, 1} = :binary.match("ABCDEFGHJKLMNPQRSTUVWXYZ", <<letter>>)
    (10 + offset) * 10000 + digits(rest, n, 3..7, :catalog_number)
  end

  defp catalog(raw, n), do: digits(unpad(raw), n, 3..7, :catalog_number)

  defp year(yy) when yy >= 57, do: 1900 + yy
  defp year(yy), do: 2000 + yy

  defp designator(line, n) do
    case field(line, 10, 17) do
      "        " ->
        nil

      <<yy::binary-size(2), launch::binary-size(3), piece::binary-size(3)>> ->
        y = year(digits(unpad(yy), n, 10..11, :international_designator))
        launch = digits(unpad(launch), n, 12..14, :international_designator)
        piece = String.trim(piece, " ")

        unless piece != "" and letters?(piece),
          do: fail(n, 15..17, :international_designator, :invalid_piece)

        Integer.to_string(y) <>
          "-" <> String.pad_leading(Integer.to_string(launch), 3, "0") <> piece
    end
  end

  defp letters?(<<>>), do: true
  defp letters?(<<c, r::binary>>) when c in ?A..?Z, do: letters?(r)
  defp letters?(_), do: false

  defp epoch(line, n) do
    y = year(uint(line, n, 19..20, :epoch_year))
    day = uint(line, n, 21..23, :epoch_day)
    if :binary.at(line, 23) != ?., do: fail(n, 24..24, :epoch_day, :expected_decimal_point)
    max_day = if :calendar.is_leap_year(y), do: 366, else: 365
    if day > max_day, do: fail(n, 21..23, :epoch_day, :out_of_range)
    ticks = digits(field(line, 25, 32), n, 25..32, :epoch_day)
    days = :calendar.date_to_gregorian_days({y, 1, 1}) - @origin + day - 1
    micros = ticks * 864

    Epoch.new!(
      days * 86400 - 43200 + div(micros, 1_000_000),
      rem(micros, 1_000_000) * 1_000_000_000,
      :utc
    )
  end

  defp unpad(<<32, rest::binary>>), do: unpad(rest)
  defp unpad(raw), do: raw
  defp uint(line, n, a..b//1 = cols, key), do: digits(unpad(field(line, a, b)), n, cols, key)

  defp optional_uint(line, n, a..b//1 = cols, key) do
    case unpad(field(line, a, b)) do
      "" -> nil
      raw -> digits(raw, n, cols, key)
    end
  end

  defp digits("", n, cols, key), do: fail(n, cols, key, :expected_digits)

  defp digits(raw, n, cols, key) do
    case accumulate(raw, 0) do
      value when is_integer(value) -> value
      _ -> fail(n, cols, key, :expected_digits)
    end
  end

  defp accumulate("", acc), do: acc
  defp accumulate(<<d, r::binary>>, acc) when d in ?0..?9, do: accumulate(r, acc * 10 + d - ?0)
  defp accumulate(_, _), do: nil

  defp angle(line, n, cols, key, max) do
    value = decimal(line, n, cols, key, 4, 10000)
    if value <= max, do: value, else: fail(n, cols, key, :out_of_range)
  end

  defp motion(line, n) do
    value = decimal(line, n, 53..63, :mean_motion_rev_per_day, 8, 100_000_000)
    if value > 0, do: value, else: fail(n, 53..63, :mean_motion_rev_per_day, :out_of_range)
  end

  defp decimal(line, n, a..b//1 = cols, key, places, base) do
    whole = digits(unpad(field(line, a, b - places - 1)), n, cols, key)
    if :binary.at(line, b - places - 1) != ?., do: fail(n, cols, key, :expected_decimal_point)
    (whole * base + digits(field(line, b - places + 1, b), n, cols, key)) / base
  end

  defp derivative(line, n) do
    case field(line, 34, 43) do
      <<sign, ?., frac::binary>> when sign in [32, ?+, ?-] ->
        sign(sign) * digits(frac, n, 34..43, :mean_motion_dot_over_2) / 100_000_000

      _ ->
        fail(n, 34..43, :mean_motion_dot_over_2, :invalid_decimal)
    end
  end

  @powers List.to_tuple(for i <- 0..14, do: Integer.pow(10, i))
  defp compact(line, n, a..b//1 = cols, key) do
    case field(line, a, b) do
      "        " ->
        0.0

      <<s, m::binary-size(5), e, d>> when s in [32, ?+, ?-] and e in [?+, ?-] and d in ?0..?9 ->
        mantissa = sign(s) * digits(unpad(m), n, cols, key)
        # Five implied decimal places, followed by a signed power of ten.
        power = sign(e) * (d - ?0) - 5

        if power > 0,
          do: mantissa * elem(@powers, power) * 1.0,
          else: mantissa / elem(@powers, -power)

      _ ->
        fail(n, cols, key, :invalid_exponential)
    end
  end

  defp sign(?-), do: -1
  defp sign(_), do: 1
end
