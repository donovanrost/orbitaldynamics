alias Orbital.Ccsds.Acm
[dest] = System.argv()
{:ok, msg} = Acm.decode_file("test/fixtures/acm/exchange.kvn")

for fmt <- [:kvn, :xml] do
  {:ok, data} = Acm.encode_to_iodata(msg, format: fmt)
  File.write!(Path.join(dest, "input.#{fmt}"), data)
end

# Exercise the XML spelling shared by both readers without any preprocessing.
{:ok, xml} = Acm.encode(%{msg | determination: %{msg.determination | children: []}}, format: :xml)
File.write!(Path.join(dest, "common.xml"), xml)
