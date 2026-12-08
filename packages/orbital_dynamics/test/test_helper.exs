profile_path = System.get_env("ORBITAL_DYNAMICS_TEST_PROFILE_PATH")

if profile_path do
  ExUnit.start(
    exclude: [:integration],
    formatters: [ExUnit.CLIFormatter, Orbital.Evidence.TestSuite.ProfileFormatter],
    orbital_dynamics_test_profile_path: profile_path
  )
else
  ExUnit.start(exclude: [:integration])
end
