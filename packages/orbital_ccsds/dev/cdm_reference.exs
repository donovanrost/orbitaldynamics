Code.require_file("cdm_examples.exs", __DIR__)
Code.require_file("../test/support/ocm_examples.ex", __DIR__)
alias Orbital.Ccsds
alias Orbital.Ccsds.{Cdm, Ndm}
[directory] = System.argv()
save = fn name, data -> File.write!(Path.join(directory, name), data) end

for name <-
      ~w(b1c2-1.kvn b1c2-2.kvn b1c2-3.kvn b1c2-4.xml p11-1.kvn p11-2.kvn p11-3.kvn p11-4.xml) do
  {:ok, m} = Cdm.decode(CdmExamples.repaired(name))

  for format <- [:kvn, :xml] do
    {:ok, data} = Cdm.encode(m, format: format)
    save.(Path.rootname(name) <> ".#{format}", data)
  end
end

# Orekit represents one Pc and treats the DCP sensitivity arrays as unitless.
adapted =
  File.read!(Path.join(directory, "p11-3.kvn"))
  |> String.replace(~r/^COLLISION_PERCENTILE[^\n]*\n/m, "")
  |> String.replace(~r/^COLLISION_PROBABILITY =.*$/m, "COLLISION_PROBABILITY = 5.7e-7")
  |> String.replace(~r/^(DCP_SENSITIVITY_VECTOR_[^\n]+) \[m(?:\/s)?\]$/m, "\\1")

save.("alternate.kvn", adapted)

read = fn file -> File.read!(Path.join("test/fixtures", file)) end
{:ok, g12} = Ccsds.decode_ndm(read.("adm/g12.xml"))
{:ok, g21} = Ccsds.decode_ndm(read.("g21.xml"))
{:ok, g22} = Ccsds.decode_ndm(OcmExamples.collection())
{:ok, cdm} = Cdm.decode(CdmExamples.repaired("b1c2-1.kvn"))
{:ok, tdm} = Ccsds.decode(read.("tdm/e01.kvn"))
{:ok, omm} = Ccsds.decode(read.("g07.kvn"))
old = %{omm | header: %{omm.header | version: "2.0", message_id: nil}}
mixed = %Ndm{messages: [cdm, Enum.at(g22.messages, 2), tdm, List.last(g12.messages)]}

for {name, doc} <- [
      g12: g12,
      g21: g21,
      g22: g22,
      mixed: mixed,
      legacy: %Ndm{messages: [old, cdm]}
    ] do
  {:ok, data} = Ccsds.encode_ndm(doc)
  save.("#{name}.xml", data)
end
