# :exhaustive is excluded until the pressure-handoff tests are made fast; then drop it.
ExUnit.start(exclude: [:integration, :exhaustive])
