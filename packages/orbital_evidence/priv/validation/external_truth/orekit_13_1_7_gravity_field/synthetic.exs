defmodule SyntheticGravity do
  @moduledoc false
  def gfc(degree) do
    header = """
    product_type gravity_field
    modelname synthetic
    earth_gravity_constant 3.986004415e14
    radius 6378136.3
    max_degree #{degree}
    errors no
    norm fully_normalized
    tide_system tide_free
    end_of_head
    """

    rows =
      for n <- 0..degree, m <- 0..n do
        {c, s} =
          case {n, m} do
            {0, 0} ->
              {1.0, 0.0}

            {1, _} ->
              {0.0, 0.0}

            {2, 0} ->
              {-0.00048416537, 0.0}

            _ ->
              scale = 1.0e-7 / (1 + n * n)

              {scale * (rem(37 * n + 47 * m, 101) - 50),
               if(m == 0, do: 0.0, else: scale * (rem(67 * n + 29 * m, 103) - 51))}
          end

        "gfc #{n} #{m} #{c} #{s}\n"
      end

    IO.iodata_to_binary([header, rows])
  end
end

case System.argv() do
  ["--gravity-fixture", path] -> File.write!(path, SyntheticGravity.gfc(120))
  _ -> :ok
end
