# Tests tagged `slow` take tens of minutes (the equivalence corpus of the 35 MB strategy artifact,
# ~1.6 s per validation); run them with `mix test --include slow`.
profile_path = System.get_env("ORBITAL_DYNAMICS_TEST_PROFILE_PATH")

if profile_path do
  ExUnit.start(
    formatters: [ExUnit.CLIFormatter, Orbital.Evidence.TestSuite.ProfileFormatter],
    orbital_dynamics_test_profile_path: profile_path,
    exclude: [slow: true]
  )
else
  ExUnit.start(exclude: [slow: true])
end
