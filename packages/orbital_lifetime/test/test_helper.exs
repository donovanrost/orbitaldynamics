ExUnit.start(exclude: [:integration])

if System.get_env("LIFETIME_NATIVE") == "1" do
  :ok =
    Orbital.Astro.Environment.NRLMSISE00.Native.load(
      "../orbital_astro/native/msis/target/release/liborbital_msis"
    )
end
