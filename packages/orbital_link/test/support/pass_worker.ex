defmodule Orbital.Link.PassWorker do
  @moduledoc false
  alias Orbital.Link.{PassCapacity, PassExample, Transmission}
  import PassExample

  def identity do
    modules =
      for m <- [
            PassCapacity,
            PassCapacity.Solver,
            PassCapacity.Native,
            PassCapacity.Radio,
            Transmission
          ],
          do: m.module_info(:md5)

    adapter = Application.app_dir(:orbital_link, "priv/pass_capacity.so") |> File.read!()
    {modules, :erlang.md5(adapter)}
  end

  def run(expected, p, scenario) do
    if expected == identity() do
      g = fn t ->
        case scenario do
          :constant -> geometry(100, 5)
          :interrupt -> geometry(100, if(t < 81 or t >= 99, do: 30, else: 0))
          :invalid -> geometry(if(t == 85, do: 0, else: 100), if(t < 81, do: 0, else: 30))
        end
      end

      a = PassCapacity.build(contact(), p, g, source(), controls())
      :ok = PassCapacity.validate_artifact(a)
      :ok = PassCapacity.replay(a, p, g)
      a
    else
      {:error, :incompatible}
    end
  rescue
    e in ArgumentError -> {:error, ArgumentError, Exception.message(e)}
  end

  def hold(args) do
    result = apply(__MODULE__, :run, args)
    Process.register(self(), :pass_result)

    receive do
      :publish -> result
    after
      15_000 -> :expired
    end
  end

  def publish, do: send(:pass_result, :publish)
end
