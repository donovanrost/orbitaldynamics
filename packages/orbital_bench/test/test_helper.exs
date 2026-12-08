# Tests tagged `slow` take tens of minutes (the equivalence corpus of the 35 MB strategy artifact,
# ~1.6 s per validation); run them with `mix test --include slow`.
ExUnit.start(exclude: [slow: true])
