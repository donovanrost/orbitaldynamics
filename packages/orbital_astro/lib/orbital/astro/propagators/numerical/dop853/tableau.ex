defmodule Orbital.Astro.Propagators.Numerical.DOP853.Tableau do
  @moduledoc false
  # Hairer, Nørsett & Wanner, DOP853. Zero-based stage indices. Row 12
  # advances the solution; rows 13 through 15 serve the continuous extension.
  @nodes {0.0, 0.05260015195876773, 0.0789002279381516, 0.1183503419072274, 0.2816496580927726,
          0.3333333333333333, 0.25, 0.3076923076923077, 0.6512820512820513, 0.6,
          0.8571428571428571, 1.0, 1.0, 0.1, 0.2, 0.7777777777777778}
  def node(stage), do: elem(@nodes, stage)

  @rows [
    {1, [{0, 0.05260015195876773}]},
    {2, [{0, 0.0197250569845379}, {1, 0.0591751709536137}]},
    {3, [{0, 0.02958758547680685}, {2, 0.08876275643042054}]},
    {4, [{0, 0.2413651341592667}, {2, -0.8845494793282861}, {3, 0.924834003261792}]},
    {5, [{0, 0.037037037037037035}, {3, 0.17082860872947386}, {4, 0.12546768756682242}]},
    {6,
     [{0, 0.037109375}, {3, 0.17025221101954405}, {4, 0.06021653898045596}, {5, -0.017578125}]},
    {7,
     [
       {0, 0.03709200011850479},
       {3, 0.17038392571223998},
       {4, 0.10726203044637328},
       {5, -0.015319437748624402},
       {6, 0.008273789163814023}
     ]},
    {8,
     [
       {0, 0.6241109587160757},
       {3, -3.3608926294469414},
       {4, -0.868219346841726},
       {5, 27.59209969944671},
       {6, 20.154067550477894},
       {7, -43.48988418106996}
     ]},
    {9,
     [
       {0, 0.47766253643826434},
       {3, -2.4881146199716677},
       {4, -0.590290826836843},
       {5, 21.230051448181193},
       {6, 15.279233632882423},
       {7, -33.28821096898486},
       {8, -0.020331201708508627}
     ]},
    {10,
     [
       {0, -0.9371424300859873},
       {3, 5.186372428844064},
       {4, 1.0914373489967295},
       {5, -8.149787010746927},
       {6, -18.52006565999696},
       {7, 22.739487099350505},
       {8, 2.4936055526796523},
       {9, -3.0467644718982196}
     ]},
    {11,
     [
       {0, 2.273310147516538},
       {3, -10.53449546673725},
       {4, -2.0008720582248625},
       {5, -17.9589318631188},
       {6, 27.94888452941996},
       {7, -2.8589982771350235},
       {8, -8.87285693353063},
       {9, 12.360567175794303},
       {10, 0.6433927460157636}
     ]},
    {12,
     [
       {0, 0.054293734116568765},
       {5, 4.450312892752409},
       {6, 1.8915178993145003},
       {7, -5.801203960010585},
       {8, 0.3111643669578199},
       {9, -0.1521609496625161},
       {10, 0.20136540080403034},
       {11, 0.04471061572777259}
     ]},
    {13,
     [
       {0, 0.056167502283047954},
       {6, 0.25350021021662483},
       {7, -0.2462390374708025},
       {8, -0.12419142326381637},
       {9, 0.15329179827876568},
       {10, 0.00820105229563469},
       {11, 0.007567897660545699},
       {12, -0.008298}
     ]},
    {14,
     [
       {0, 0.03183464816350214},
       {5, 0.028300909672366776},
       {6, 0.053541988307438566},
       {7, -0.05492374857139099},
       {10, -0.00010834732869724932},
       {11, 0.0003825710908356584},
       {12, -0.00034046500868740456},
       {13, 0.1413124436746325}
     ]},
    {15,
     [
       {0, -0.42889630158379194},
       {5, -4.697621415361164},
       {6, 7.683421196062599},
       {7, 4.06898981839711},
       {8, 0.3567271874552811},
       {12, -0.0013990241651590145},
       {13, 2.9475147891527724},
       {14, -9.15095847217987}
     ]},
    {:err3,
     [
       {0, -0.18980075407240762},
       {5, 4.450312892752409},
       {6, 1.8915178993145003},
       {7, -5.801203960010585},
       {8, -0.4226823213237919},
       {9, -0.1521609496625161},
       {10, 0.20136540080403034},
       {11, 0.02265179219836082}
     ]},
    {:err5,
     [
       {0, 0.01312004499419488},
       {5, -1.2251564463762044},
       {6, -0.4957589496572502},
       {7, 1.6643771824549864},
       {8, -0.35032884874997366},
       {9, 0.3341791187130175},
       {10, 0.08192320648511571},
       {11, -0.022355307863886294}
     ]},
    {:dense0,
     [
       {0, -8.428938276109013},
       {5, 0.5667149535193777},
       {6, -3.0689499459498917},
       {7, 2.38466765651207},
       {8, 2.117034582445028},
       {9, -0.871391583777973},
       {10, 2.2404374302607883},
       {11, 0.6315787787694688},
       {12, -0.08899033645133331},
       {13, 18.148505520854727},
       {14, -9.194632392478356},
       {15, -4.436036387594894}
     ]},
    {:dense1,
     [
       {0, 10.427508642579134},
       {5, 242.28349177525817},
       {6, 165.20045171727028},
       {7, -374.5467547226902},
       {8, -22.113666853125306},
       {9, 7.733432668472264},
       {10, -30.674084731089398},
       {11, -9.332130526430229},
       {12, 15.697238121770845},
       {13, -31.139403219565178},
       {14, -9.35292435884448},
       {15, 35.81684148639408}
     ]},
    {:dense2,
     [
       {0, 19.985053242002433},
       {5, -387.0373087493518},
       {6, -189.17813819516758},
       {7, 527.8081592054236},
       {8, -11.57390253995963},
       {9, 6.8812326946963},
       {10, -1.0006050966910838},
       {11, 0.7777137798053443},
       {12, -2.778205752353508},
       {13, -60.19669523126412},
       {14, 84.32040550667716},
       {15, 11.99229113618279}
     ]},
    {:dense3,
     [
       {0, -25.69393346270375},
       {5, -154.18974869023643},
       {6, -231.5293791760455},
       {7, 357.6391179106141},
       {8, 93.40532418362432},
       {9, -37.45832313645163},
       {10, 104.0996495089623},
       {11, 29.8402934266605},
       {12, -43.53345659001114},
       {13, 96.32455395918828},
       {14, -39.17726167561544},
       {15, -149.72683625798564}
     ]}
  ]

  # Expand each stage once, naming its derivative so subsequent rows can use it
  # directly. Position and velocity use the same three-component row builder.
  defp stage(i), do: Macro.var(:"stage_#{i}", __MODULE__)
  defp weights(row), do: @rows |> List.keyfind(row, 0) |> elem(1)

  defp state_vector(row, group, aug) do
    components =
      for axis <- 0..2 do
        weights(row)
        |> Enum.map(fn {index, coefficient} ->
          group_ast = quote do: elem(unquote(stage(index)), unquote(group))
          state = if aug, do: quote(do: hd(unquote(group_ast))), else: group_ast
          quote do: unquote(coefficient) * elem(unquote(state), unquote(axis))
        end)
        |> Enum.reduce(fn term, sum -> quote do: unquote(sum) + unquote(term) end)
      end

    {:{}, [], components}
  end

  defp vector(row, group, false), do: state_vector(row, group, false)

  defp vector(row, group, true) do
    terms = weights(row)
    args = for {i, _} <- terms, do: quote(do: elem(unquote(stage(i)), unquote(group)))
    name = :"weighted_#{row}"
    quote do: unquote(__MODULE__).unquote(name)(unquote_splicing(args))
  end

  for {row, terms} <- @rows, row not in [:err3, :err5] do
    name = :"weighted_#{row}"
    heads = for {i, _} <- terms, do: Macro.var(:"v#{i}", nil)
    tails = for {i, _} <- terms, do: Macro.var(:"rest#{i}", nil)
    patterns = Enum.zip_with(heads, tails, fn x, xs -> quote do: [unquote(x) | unquote(xs)] end)

    components =
      for axis <- 0..2 do
        Enum.zip_with(terms, heads, fn {_, w}, x ->
          quote do: unquote(w) * elem(unquote(x), unquote(axis))
        end)
        |> Enum.reduce(fn x, acc -> quote do: unquote(acc) + unquote(x) end)
      end

    @doc false
    def unquote(name)(unquote_splicing(patterns)) do
      [{unquote_splicing(components)} | unquote(name)(unquote_splicing(tails))]
    end

    def unquote(name)(unquote_splicing(List.duplicate([], length(terms)))), do: []
  end

  defp pair(row, aug), do: {vector(row, 0, aug), vector(row, 1, aug)}

  defp error_pair(row, aug), do: {state_vector(row, 0, aug), state_vector(row, 1, aug)}

  defp stages(range, rhs, t, y, h, aug) do
    for i <- range do
      quote do
        unquote(stage(i)) =
          derivative(
            unquote(rhs),
            unquote(t) + unquote(h) * unquote(elem(@nodes, i)),
            shift(unquote(y), unquote(pair(i, aug)), unquote(h))
          )
      end
    end
  end

  defmacro trial(rhs, t, y, h, first, opts), do: trial_ast(rhs, t, y, h, first, opts, false)

  defmacro augmented_trial(rhs, t, y, h, first, opts),
    do: trial_ast(rhs, t, y, h, first, opts, true)

  defp trial_ast(rhs, t, y, h, first, opts, aug) do
    quote do
      unquote(stage(0)) = unquote(first)
      unquote_splicing(stages(1..11, rhs, t, y, h, aug))
      next = shift(unquote(y), unquote(pair(12, aug)), unquote(h))
      scale = scales(unquote(y), next, unquote(opts))
      e5 = norm2(unquote(error_pair(:err5, aug)), scale)
      e3 = norm2(unquote(error_pair(:err3, aug)), scale)
      error = if e5 == 0, do: 0.0, else: unquote(h) * e5 / :math.sqrt(6 * (e5 + 0.01 * e3))
      {next, {unquote_splicing(Enum.map(0..11, &stage/1))}, error}
    end
  end

  defmacro dense(rhs, t, y, h, ks), do: dense_ast(rhs, t, y, h, ks, false)
  defmacro augmented_dense(rhs, t, y, h, ks), do: dense_ast(rhs, t, y, h, ks, true)

  defp dense_ast(rhs, t, y, h, ks, aug) do
    dense_rows =
      for group <- 0..1 do
        vectors = for row <- [:dense0, :dense1, :dense2, :dense3], do: vector(row, group, aug)
        {:{}, [], vectors}
      end

    quote do
      {unquote_splicing(Enum.map(0..12, &stage/1))} = unquote(ks)
      unquote_splicing(stages(13..15, rhs, t, y, h, aug))
      {unquote_splicing(dense_rows)}
    end
  end

  @doc false
  def coefficients(row), do: weights(row)
end
