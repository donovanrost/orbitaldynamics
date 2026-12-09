import java.nio.file.*;
import java.io.*;
import java.util.*;
import org.hipparchus.geometry.euclidean.threed.*;
import org.hipparchus.ode.nonstiff.DormandPrince853Integrator;
import org.orekit.bodies.*;
import org.orekit.frames.*;
import org.orekit.forces.gravity.J2OnlyPerturbation;
import org.orekit.orbits.*;
import org.orekit.propagation.SpacecraftState;
import org.orekit.data.*;
import org.orekit.propagation.numerical.NumericalPropagator;
import org.orekit.time.*;
import org.orekit.utils.*;

/** Independent library computations using explicit matched inputs, not Elixir states. */
public final class MissionBaseline {
  private static double n(Properties p, String key) { return Double.parseDouble(p.getProperty(key)); }
  public static void main(String[] args) throws Exception {
    Locale.setDefault(Locale.ROOT);
    Path dir = Path.of(args[0]);
    Properties p = new Properties();
    try (Reader r = Files.newBufferedReader(dir.resolve("case.properties"))) { p.load(r); }
    Frame inertial = FramesFactory.getEME2000();
    DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(dir.toFile()));
    TimeScalesFactory.addUTCTAIOffsetsLoader(() -> List.of(new OffsetModel(
      new DateComponents(2017, 1, 1), (int)n(p, "tai_minus_utc_s"))));
    AbsoluteDate epoch = new AbsoluteDate(p.getProperty("epoch_utc"), TimeScalesFactory.getUTC());
    EOPHistory history = FramesFactory.getEOPHistory(IERSConventions.IERS_2010, true);
    if (history.getStartDate().compareTo(epoch) >= 0 ||
        history.getEndDate().compareTo(epoch.shiftedBy(n(p,"duration_s"))) <= 0)
      throw new IllegalStateException("Missing observed EOP coverage");
    Frame fixed = FramesFactory.getITRF(IERSConventions.IERS_2010, true);
    double mu = n(p,"mu_m3_s2"), radius = n(p,"radius_m");
    CircularOrbit initial = new CircularOrbit(n(p,"semi_major_axis_m"), 0, 0,
      Math.toRadians(n(p,"inclination_deg")), Math.toRadians(n(p,"raan_deg")),
      Math.toRadians(n(p,"argument_of_latitude_deg")), PositionAngleType.TRUE, inertial, epoch, mu);
    double[] abs = {1e-5,1e-5,1e-5,1e-8,1e-8,1e-8,1e-6};
    double[] rel = {1e-13,1e-13,1e-13,1e-13,1e-13,1e-13,1e-13};
    NumericalPropagator propagator = new NumericalPropagator(new DormandPrince853Integrator(0.001,30,abs,rel));
    propagator.setOrbitType(OrbitType.CARTESIAN);
    propagator.setInitialState(new SpacecraftState(initial));
    // NumericalPropagator supplies Newtonian attraction; this adds only J2.
    propagator.addForceModel(new J2OnlyPerturbation(mu, radius, n(p,"j2"), inertial));
    GeodeticPoint target = new GeodeticPoint(Math.toRadians(n(p,"target_latitude_deg")),
      Math.toRadians(n(p,"target_longitude_deg")), n(p,"target_altitude_m"));
    OneAxisEllipsoid earth = new OneAxisEllipsoid(Constants.WGS84_EARTH_EQUATORIAL_RADIUS,
      Constants.WGS84_EARTH_FLATTENING, fixed);
    TopocentricFrame site = new TopocentricFrame(earth, target, "station");
    try (PrintWriter out = new PrintWriter(Files.newBufferedWriter(Path.of(args[1])))) {
      out.println("{\"samples\":[");
      for (int t = 0; t <= n(p,"duration_s"); t += (int)n(p,"sample_step_s")) {
        AbsoluteDate date = epoch.shiftedBy(t);
        SpacecraftState state = propagator.propagate(date);
        PVCoordinates a = state.getPVCoordinates(inertial), b = state.getPVCoordinates(fixed);
        if (t > 0) out.println(",");
        out.printf("{\"elapsed_s\":%d,\"eme2000\":[%s,%s],\"itrf\":[%s,%s],\"range_m\":%.17g,\"elevation_deg\":%.17g}",
          t, vector(a.getPosition()), vector(a.getVelocity()), vector(b.getPosition()), vector(b.getVelocity()),
          site.getRange(b.getPosition(),fixed,date), Math.toDegrees(site.getElevation(b.getPosition(),fixed,date)));
      }
      out.println("]}");
    }
  }
  private static String vector(Vector3D v) {
    return String.format(Locale.ROOT,"[%.17g,%.17g,%.17g]",v.getX(),v.getY(),v.getZ());
  }
}
