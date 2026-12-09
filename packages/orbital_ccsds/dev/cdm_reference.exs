Code.require_file("../test/fixtures/cdm/examples.ex", __DIR__)
[directory] = System.argv()

for name <-
      ~w(b1c2-1.kvn b1c2-2.kvn b1c2-3.kvn b1c2-4.xml p11-1.kvn p11-2.kvn p11-3.kvn p11-4.xml) do
  bytes = CdmExamples.repaired(name)
  File.write!(Path.join(directory, name), bytes)
end

# Orekit represents one Pc and treats the DCP sensitivity arrays as unitless.
adapted =
  CdmExamples.repaired("p11-3.kvn")
  |> String.replace(~r/^COLLISION_PERCENTILE[^\n]*\n/m, "")
  |> String.replace(~r/^(COLLISION_PROBABILITY +)=.*$/m, "\\1= 5.7e-7")
  |> String.replace(~r/^(DCP_SENSITIVITY_VECTOR_[^\n]+) \[m(?:\/s)?\]$/m, "\\1")

File.write!(Path.join(directory, "alternate.kvn"), adapted)
