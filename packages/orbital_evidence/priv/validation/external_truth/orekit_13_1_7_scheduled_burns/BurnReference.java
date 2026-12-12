import java.io.PrintWriter;
import java.util.Locale;
import org.hipparchus.CalculusFieldElement;
import org.hipparchus.geometry.euclidean.threed.Rotation;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.hipparchus.ode.nonstiff.ClassicalRungeKuttaIntegrator;
import org.orekit.attitudes.FrameAlignedProvider;
import org.orekit.attitudes.LofOffset;
import org.orekit.bodies.OneAxisEllipsoid;
import org.orekit.forces.drag.*;
import org.orekit.forces.gravity.J2OnlyPerturbation;
import org.orekit.forces.maneuvers.*;
import org.orekit.frames.*;
import org.orekit.models.earth.atmosphere.SimpleExponentialAtmosphere;
import org.orekit.orbits.*;
import org.orekit.propagation.SpacecraftState;
import org.orekit.propagation.events.DateDetector;
import org.orekit.propagation.numerical.NumericalPropagator;
import org.orekit.time.*;
import org.orekit.utils.PVCoordinates;

/** Cartesian km, km/s and kg for matched terrestrial orbit transfers. */
public class BurnReference {
    static final double MU = 3.986004418e14;
    static final Frame FRAME = FramesFactory.getEME2000();
    static final AbsoluteDate EPOCH = AbsoluteDate.J2000_EPOCH;

    static void addDrag(NumericalPropagator solver) {
        var spin = new Transform(EPOCH, Rotation.IDENTITY, new Vector3D(0, 0, 7.292115e-5));
        var rotating = new Frame(FRAME, new TransformProvider() {
            public Transform getTransform(AbsoluteDate date) {
                return spin.shiftedBy(date.durationFrom(EPOCH));
            }
            public <T extends CalculusFieldElement<T>> FieldTransform<T> getTransform(FieldAbsoluteDate<T> date) {
                return new FieldTransform<>(date.getField(), spin).shiftedBy(date.durationFrom(EPOCH));
            }
        }, "uniform rotation", false);
        var earth = new OneAxisEllipsoid(6378136.3, 0, rotating);
        solver.addForceModel(new DragForce(new SimpleExponentialAtmosphere(earth, 3.89e-12, 400000, 60000),
                                           new IsotropicDrag(4.0, 2.2), false));
    }

    static NumericalPropagator propagator(String name, double startShift, double durationShift, double thrustShift) {
        boolean geo = name.equals("geo");
        double radius = geo ? 42164000 : 6778136.3;
        var pv = new PVCoordinates(new Vector3D(radius,0,0), new Vector3D(0, Math.sqrt(MU/radius), 0));
        var solver = new NumericalPropagator(new ClassicalRungeKuttaIntegrator(1.0));
        solver.setOrbitType(OrbitType.CARTESIAN);
        solver.setInitialState(new SpacecraftState(new CartesianOrbit(pv, FRAME, EPOCH, MU)).withMass(100));
        solver.addForceModel(new J2OnlyPerturbation(MU, 6378136.3, 0.00108262668, FRAME));
        var local = new LofOffset(FRAME, LOFType.VNC);
        if (name.equals("impulse")) {
            solver.addEventDetector(new ImpulseManeuver(new DateDetector(EPOCH.shiftedBy(300)), local, new Vector3D(15,2,1), 300));
            solver.addEventDetector(new ImpulseManeuver(new DateDetector(EPOCH.shiftedBy(1500)), new FrameAlignedProvider(FRAME), new Vector3D(1,8,-1), 300));
        } else {
            if (!geo) addDrag(solver);
            var burn = new ConstantThrustManeuver(EPOCH.shiftedBy(300 + startShift), (geo ? 3600 : 180) + durationShift,
                (geo ? 1 : 12) + thrustShift, 300, local, geo ? Vector3D.PLUS_J : Vector3D.PLUS_I);
            solver.addForceModel(burn);
            for (var driver : burn.getParametersDrivers()) {
                if (driver.getName().equals("_START") || driver.getName().equals("_STOP") ||
                    driver.getName().equals("thrust") || driver.getName().equals("flow rate")) driver.setSelected(true);
            }
        }
        return solver;
    }

    static double[] evaluate(String name, int t, int axis, double h) {
        var solver = propagator(name, axis == 0 ? h : 0, axis == 1 ? h : 0, axis == 2 ? h : 0);
        var pv = solver.propagate(EPOCH.shiftedBy(t)).getPVCoordinates(FRAME);
        return new double[]{pv.getPosition().getX(), pv.getPosition().getY(), pv.getPosition().getZ(),
                            pv.getVelocity().getX(), pv.getVelocity().getY(), pv.getVelocity().getZ()};
    }

    static void write(String name, int t, PrintWriter out, PrintWriter derivatives) {
        var solver = propagator(name, 0, 0, 0);
        var matrices = name.equals("impulse") ? null : solver.setupMatricesComputation("stm", org.hipparchus.linear.MatrixUtils.createRealIdentityMatrix(7), null);
        var state = solver.propagate(EPOCH.shiftedBy(t));
        if (matrices != null && t > 0) {
            var jac = matrices.getParametersJacobian(state);
            var columns = matrices.getJacobiansColumnsNames();
            int start = columns.indexOf("Span_START0"), stop = columns.indexOf("Span_STOP0");
            int thrust = columns.indexOf("Spanthrust0"), flow = columns.indexOf("Spanflow rate0");
            var fd = new double[3][6];
            for (int axis = 0; axis < 3; axis++) {
                double h = axis == 2 ? 0.01 : 0.25;
                var plus = evaluate(name, t, axis, h);
                var minus = evaluate(name, t, axis, -h);
                for (int row = 0; row < 6; row++) fd[axis][row] = (plus[row] - minus[row]) / (2000*h);
            }
            for (int i = 0; i < 6; i++) {
                derivatives.printf(Locale.ROOT, "%s,%d,%d,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g%n", name, t, i,
                    fd[0][i], fd[1][i], fd[2][i],
                    (jac.getEntry(i,start) + jac.getEntry(i,stop))/1000,
                    jac.getEntry(i,stop)/1000,
                    (jac.getEntry(i,thrust) - jac.getEntry(i,flow)/(300*9.80665))/1000);
            }
        }
        var x = state.getPVCoordinates(FRAME);
        out.printf(Locale.ROOT,"%s,%d", name,t);
        for (var v : new Vector3D[]{x.getPosition(),x.getVelocity()})
            for (double k : v.toArray()) out.printf(Locale.ROOT,",%.17g",k/1000);
        out.printf(Locale.ROOT,",%.17g%n",state.getMass());
    }
    public static void main(String[] args) throws Exception {
        try (var out = new PrintWriter(args[0]); var derivatives = new PrintWriter(args[1])) {
            out.println("case,t_s,x_km,y_km,z_km,vx_km_s,vy_km_s,vz_km_s,mass_kg");
            derivatives.println("case,t_s,row,start_fd,duration_fd,thrust_fd,start_driver,duration_driver,thrust_driver");
            for (String name : new String[]{"impulse","finite","geo"}) for (int t : new int[]{0, 350, 600, 1800, 4200}) write(name,t,out,derivatives);
        }
    }
}
