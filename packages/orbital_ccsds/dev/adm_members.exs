# Split examples with repeated blocks or a collection for single-member Orekit accessors.
dest = System.fetch_env!("ADM_EXCHANGE")
alias Orbital.Ccsds.{Apm, Aem}
collection = File.read!("test/fixtures/adm/g12.xml") |> String.replace(~r/<acm\b.*<\/acm>/s, "")
{:ok, [apm, aem]} = Orbital.Ccsds.decode_ndm(collection)

for {msg, family, name} <- [{apm, Apm, "g12-apm"}, {aem, Aem, "g12-aem"}] do
  {:ok, xml} = family.encode(msg, format: :xml)
  File.write!(Path.join(dest, name <> ".xml"), xml)
end

{:ok, msg} = Apm.decode(File.read!("test/fixtures/adm/v2-apm3.kvn"))
[s] = msg.segments

for {b, i} <- Enum.with_index(s.blocks), b.type == "QUAT" do
  {:ok, bytes} = Apm.encode(%{msg | segments: [%{s | blocks: [b]}]})
  File.write!(Path.join(dest, "g3-quat#{i}.kvn"), bytes)
end

{:ok, bytes} = Apm.encode(%{msg | segments: [%{s | blocks: Enum.drop(s.blocks, 1)}]})
File.write!(Path.join(dest, "g3-remaining.kvn"), bytes)
