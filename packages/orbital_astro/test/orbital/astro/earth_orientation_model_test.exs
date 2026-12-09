defmodule Orbital.Astro.EarthOrientationModelTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.EarthOrientation.{Model, Matrix}
  # Numerical fixtures and component tolerances from ERFA 2.0.1 t_erfa_c.c.
  defp sec(mjd), do: (mjd - 51544.5) * 86400
  defp century(mjd), do: Model.centuries(sec(mjd))

  test "sidereal time and equation of origins at MJD 53736" do
    t = sec(53736)
    assert_in_delta Model.gmst82(t), 1.754174981860675096, 1.0e-12
    assert_in_delta Model.gmst06(t, t), 1.754174971870091203, 1.0e-12
    assert_in_delta Model.gst06(t, t), 1.754166137675019159, 1.0e-12
    assert_in_delta Model.eo06(t), -0.1332882371941833644e-2, 1.0e-15
    assert_in_delta Model.ee06(t), -0.8834195072043790156e-5, 1.0e-15
  end

  test "eors" do
    m =
      {{0.9999989440476103608, -0.1332881761240011518e-2, -0.5790767434730085097e-3},
       {0.1332858254308954453e-2, 0.9999991109044505944, -0.4097782710401555759e-4},
       {0.5791308472168153320e-3, 0.4020595661593994396e-4, 0.9999998314954572365}}

    assert_in_delta Model.eors(m, -0.1220040848472271978e-7), -0.1332882715130744606e-2, 1.0e-14
  end

  test "pmat06" do
    m = Model.pmat06(century(50123.9999))
    assert_in_delta elem(elem(m, 0), 0), 0.9999995505176007047, 1.0e-12
    assert_in_delta elem(elem(m, 0), 1), 0.8695404617348208406e-3, 1.0e-14
    assert_in_delta elem(elem(m, 0), 2), 0.3779735201865589104e-3, 1.0e-14
    assert_in_delta elem(elem(m, 1), 0), -0.8695404723772031414e-3, 1.0e-14
    assert_in_delta elem(elem(m, 1), 1), 0.9999996219496027161, 1.0e-12
    assert_in_delta elem(elem(m, 1), 2), -0.1361752497080270143e-6, 1.0e-14
    assert_in_delta elem(elem(m, 2), 0), -0.3779734957034089490e-3, 1.0e-14
    assert_in_delta elem(elem(m, 2), 1), -0.1924880847894457113e-6, 1.0e-14
    assert_in_delta elem(elem(m, 2), 2), 0.9999999285679971958, 1.0e-12
  end

  test "pfw06" do
    actual = Model.pfw06(century(50123.9999))
    assert_in_delta elem(actual, 0), -0.2243387670997995690e-5, 1.0e-16
    assert_in_delta elem(actual, 1), 0.4091014602391312808, 1.0e-12
    assert_in_delta elem(actual, 2), -0.9501954178013031895e-3, 1.0e-14
    assert_in_delta elem(actual, 3), 0.4091014316587367491, 1.0e-12
  end

  test "nut06a" do
    actual = Model.nut06a(century(53736))
    assert_in_delta elem(actual, 0), -0.9630912025820308797e-5, 1.0e-13
    assert_in_delta elem(actual, 1), 0.4063238496887249798e-4, 1.0e-13
  end

  test "pnm06a" do
    actual = Model.pnm06a(century(50123.9999))
    assert_in_delta elem(elem(actual, 0), 0), 0.9999995832794205484, 1.0e-12
    assert_in_delta elem(elem(actual, 0), 1), 0.8372382772630962111e-3, 1.0e-14
    assert_in_delta elem(elem(actual, 0), 2), 0.3639684771140623099e-3, 1.0e-14
    assert_in_delta elem(elem(actual, 1), 0), -0.8372533744743683605e-3, 1.0e-14
    assert_in_delta elem(elem(actual, 1), 1), 0.9999996486492861646, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 2), 0.4132905944611019498e-4, 1.0e-14
    assert_in_delta elem(elem(actual, 2), 0), -0.3639337469629464969e-3, 1.0e-14
    assert_in_delta elem(elem(actual, 2), 1), -0.4163377605910663999e-4, 1.0e-14
    assert_in_delta elem(elem(actual, 2), 2), 0.9999999329094260057, 1.0e-12
  end

  test "bpn2xy" do
    rbpn =
      {{9.999962358680738e-1, -2.516417057665452e-3, -1.093569785342370e-3},
       {2.516462370370876e-3, 9.999968329010883e-1, 4.006159587358310e-5},
       {1.093465510215479e-3, -4.281337229063151e-5, 9.999994012499173e-1}}

    actual = Model.xy(rbpn)
    assert_in_delta elem(actual, 0), 1.093465510215479e-3, 1.0e-12
    assert_in_delta elem(actual, 1), -4.281337229063151e-5, 1.0e-12
  end

  test "s06" do
    x = 0.5791308486706011000e-3
    y = 0.4020579816732961219e-4
    actual = Model.s06(century(53736), x, y)
    assert_in_delta actual, -0.1220032213076463117e-7, 1.0e-18
  end

  test "xys06a" do
    actual = Model.xys(sec(53736))
    assert_in_delta elem(actual, 0), 0.5791308482835292617e-3, 1.0e-14
    assert_in_delta elem(actual, 1), 0.4020580099454020310e-4, 1.0e-15
    assert_in_delta elem(actual, 2), -0.1220032294164579896e-7, 1.0e-18
  end

  test "bp06" do
    actual = Model.bias()
    assert_in_delta elem(elem(actual, 0), 0), 0.9999999999999942497, 1.0e-12
    assert_in_delta elem(elem(actual, 0), 1), -0.7078368960971557145e-7, 1.0e-14
    assert_in_delta elem(elem(actual, 0), 2), 0.8056213977613185606e-7, 1.0e-14
    assert_in_delta elem(elem(actual, 1), 0), 0.7078368694637674333e-7, 1.0e-14
    assert_in_delta elem(elem(actual, 1), 1), 0.9999999999999969484, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 2), 0.3305943742989134124e-7, 1.0e-14
    assert_in_delta elem(elem(actual, 2), 0), -0.8056214211620056792e-7, 1.0e-14
    assert_in_delta elem(elem(actual, 2), 1), -0.3305943172740586950e-7, 1.0e-14
    assert_in_delta elem(elem(actual, 2), 2), 0.9999999999999962084, 1.0e-12
  end

  test "era00" do
    actual = Model.era(sec(54388))
    assert_in_delta actual, 0.4022837240028158102, 1.0e-12
  end

  test "sp00" do
    actual = Model.sp(century(52541))
    assert_in_delta actual, -0.6216698469981019309e-11, 1.0e-12
  end

  test "pom00" do
    xp = 2.55060238e-7
    yp = 1.860359247e-6
    sp = -0.1367174580728891460e-10
    actual = Model.polar(xp, yp, sp)
    assert_in_delta elem(elem(actual, 0), 0), 0.9999999999999674721, 1.0e-12
    assert_in_delta elem(elem(actual, 0), 1), -0.1367174580728846989e-10, 1.0e-16
    assert_in_delta elem(elem(actual, 0), 2), 0.2550602379999972345e-6, 1.0e-16
    assert_in_delta elem(elem(actual, 1), 0), 0.1414624947957029801e-10, 1.0e-16
    assert_in_delta elem(elem(actual, 1), 1), 0.9999999999982695317, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 2), -0.1860359246998866389e-5, 1.0e-16
    assert_in_delta elem(elem(actual, 2), 0), -0.2550602379741215021e-6, 1.0e-16
    assert_in_delta elem(elem(actual, 2), 1), 0.1860359247002414021e-5, 1.0e-16
    assert_in_delta elem(elem(actual, 2), 2), 0.9999999999982370039, 1.0e-12
  end

  test "c2ixys" do
    x = 0.5791308486706011000e-3
    y = 0.4020579816732961219e-4
    s = -0.1220040848472271978e-7
    actual = Model.celestial(x, y, s)
    assert_in_delta elem(elem(actual, 0), 0), 0.9999998323037157138, 1.0e-12
    assert_in_delta elem(elem(actual, 0), 1), 0.5581984869168499149e-9, 1.0e-12
    assert_in_delta elem(elem(actual, 0), 2), -0.5791308491611282180e-3, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 0), -0.2384261642670440317e-7, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 1), 0.9999999991917468964, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 2), -0.4020579110169668931e-4, 1.0e-12
    assert_in_delta elem(elem(actual, 2), 0), 0.5791308486706011000e-3, 1.0e-12
    assert_in_delta elem(elem(actual, 2), 1), 0.4020579816732961219e-4, 1.0e-12
    assert_in_delta elem(elem(actual, 2), 2), 0.9999998314954627590, 1.0e-12
  end

  test "c2tcio" do
    era = 1.75283325530307

    rc2i =
      {{0.9999998323037164738, 0.5581526271714303683e-9, -0.5791308477073443903e-3},
       {-0.2384266227524722273e-7, 0.9999999991917404296, -0.4020594955030704125e-4},
       {0.5791308472168153320e-3, 0.4020595661593994396e-4, 0.9999998314954572365}}

    rpom =
      {{0.9999999999999674705, -0.1367174580728847031e-10, 0.2550602379999972723e-6},
       {0.1414624947957029721e-10, 0.9999999999982694954, -0.1860359246998866338e-5},
       {-0.2550602379741215275e-6, 0.1860359247002413923e-5, 0.9999999999982369658}}

    actual = Matrix.multiply(rpom, Matrix.multiply(Matrix.rz(era), rc2i))
    assert_in_delta elem(elem(actual, 0), 0), -0.1810332128307110439, 1.0e-12
    assert_in_delta elem(elem(actual, 0), 1), 0.9834769806938470149, 1.0e-12
    assert_in_delta elem(elem(actual, 0), 2), 0.6555535638685466874e-4, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 0), -0.9834768134135996657, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 1), -0.1810332203649448367, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 2), 0.5749801116141106528e-3, 1.0e-12
    assert_in_delta elem(elem(actual, 2), 0), 0.5773474014081407076e-3, 1.0e-12
    assert_in_delta elem(elem(actual, 2), 1), 0.3961832391772658944e-4, 1.0e-12
    assert_in_delta elem(elem(actual, 2), 2), 0.9999998325501691969, 1.0e-12
  end

  test "c2t06a" do
    xp = 2.55060238e-7
    yp = 1.860359247e-6
    {x, y, s} = Model.xys(sec(53736))

    actual =
      Matrix.multiply(
        Model.polar(xp, yp, Model.sp(century(53736))),
        Matrix.multiply(Matrix.rz(Model.era(sec(53736))), Model.celestial(x, y, s))
      )

    assert_in_delta elem(elem(actual, 0), 0), -0.1810332128305897282, 1.0e-12
    assert_in_delta elem(elem(actual, 0), 1), 0.9834769806938592296, 1.0e-12
    assert_in_delta elem(elem(actual, 0), 2), 0.6555550962998436505e-4, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 0), -0.9834768134136214897, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 1), -0.1810332203649130832, 1.0e-12
    assert_in_delta elem(elem(actual, 1), 2), 0.5749800844905594110e-3, 1.0e-12
    assert_in_delta elem(elem(actual, 2), 0), 0.5773474024748545878e-3, 1.0e-12
    assert_in_delta elem(elem(actual, 2), 1), 0.3961816829632690581e-4, 1.0e-12
    assert_in_delta elem(elem(actual, 2), 2), 0.9999998325501747785, 1.0e-12
  end
end
