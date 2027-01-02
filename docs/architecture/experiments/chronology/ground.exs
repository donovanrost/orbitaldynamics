# Run inside the Foundation test environment, using the same file as the Rust probe.
alias Orbital.Foundation.{Epoch, LeapSeconds, TimeScale, Utc}
[output, digest] = System.argv()

{:ok, table} =
  LeapSeconds.pin(File.read!("test/support/Leap_Second.dat"), :leap_second_dat, digest)

%{sha256: ^digest, expires_on: ~D[2027-06-28], last_entry: {536_500_800, 37}} =
  LeapSeconds.provenance(table)

# Current planning policy keeps the last offset past the declared expiry.
37 = LeapSeconds.tai_minus_utc(LeapSeconds.expiry(table), table)
{:ok, before} = Utc.parse("2016-12-31T23:59:59", table)
{:ok, after_step} = Utc.parse("2017-01-01T00:00:00", table)
{:ok, {2, 0}} = Utc.diff(after_step, before, table)
{:ok, inserted} = Utc.parse("2016-12-31T23:59:60.000000000000001", table)
{:error, :unrepresentable_utc_leap_second} = Utc.to_epoch(inserted, table)
{:ok, tai} = Utc.to_tai(inserted, table)
{:ok, ^inserted} = Utc.from_tai(tai, table)
{:error, :missing_ut1_utc} = Epoch.convert(tai, :ut1, leap_seconds: table)
"usno_circular_179_eq_2_6" = TimeScale.tdb_model_id(:circular_179)

rows =
  for "ground " <> row <- File.stream!(output) do
    [kind | values] = String.split(row)

    case {kind, Enum.map(values, &String.to_integer/1)} do
      {"inserted", [s, f]} ->
        ^tai = Epoch.new!(s, f, :tai)

      {"tdb", [s, whole, frac]} ->
        input = Epoch.new!(s, 123_456_789_000_000, :tai)
        expected = Epoch.new!(whole, frac, :tdb)
        ^expected = Epoch.convert!(input, :tdb, tdb_model: :circular_179)

      {"gps", [ns, fs]} ->
        gps = Epoch.new!(0, ns * 1_000_000, :gps)
        expected = Epoch.new!(0, fs, :tai)
        ^expected = Epoch.convert!(gps, :tai)
        ^gps = Epoch.convert!(expected, :gps)
    end

    kind
  end

%{"inserted" => 1, "tdb" => 3, "gps" => 6} = Enum.frequencies(rows)
IO.puts("Foundation agreed on all ten exact rows and refused missing UT1 evidence")
