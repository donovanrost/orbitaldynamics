import java.io.*;
import java.nio.file.*;
import java.util.*;
import org.hipparchus.CalculusFieldElement;
import org.hipparchus.geometry.euclidean.threed.*;
import org.hipparchus.ode.nonstiff.ClassicalRungeKuttaIntegrator;
import org.orekit.bodies.OneAxisEllipsoid;
import org.orekit.forces.drag.*;
import org.orekit.forces.gravity.J2OnlyPerturbation;
import org.orekit.frames.*;
import org.orekit.models.earth.atmosphere.SimpleExponentialAtmosphere;
import org.orekit.orbits.*;
import org.orekit.propagation.*;
import org.orekit.propagation.numerical.NumericalPropagator;
import org.orekit.time.*;
import org.orekit.utils.PVCoordinates;

/** Cartesian variational companion to the pinned state envelope. */
public class GenerateMatrices {
    final Properties inputs;
    final String prefix;
    GenerateMatrices(Properties inputs, int index) {
        this.inputs = inputs;
        prefix = "case." + index + ".";
    }
    String value(String key) { return inputs.getProperty(prefix + key); }
    double number(String key) { return Double.parseDouble(value(key)); }
    Vector3D vector(String key) {
        return new Vector3D(Arrays.stream(value(key).split(",")).mapToDouble(Double::parseDouble).toArray());
    }
    void write(PrintWriter out) {
        var epoch = new AbsoluteDate(2000, 1, 1, 12, 0, 0, TimeScalesFactory.getTDB());
        var frame = FramesFactory.getEME2000();
        var spin = new Transform(epoch, Rotation.IDENTITY, new Vector3D(0,0,number("earth_rotation_rate_rad_s")));
        var rotating = new Frame(frame, new TransformProvider() {
            public Transform getTransform(AbsoluteDate date) {
                return spin.shiftedBy(date.durationFrom(epoch));
            }
            public <T extends CalculusFieldElement<T>> FieldTransform<T> getTransform(FieldAbsoluteDate<T> date) {
                return new FieldTransform<>(date.getField(),spin).shiftedBy(date.durationFrom(epoch));
            }
        }, "rotating", false);
        double mu = 1e9 * number("mu_km3_s2");
        double radius = 1000 * number("equatorial_radius_km");
        var orbit = new CartesianOrbit(new PVCoordinates(vector("initial_position_km").scalarMultiply(1000),
            vector("initial_velocity_km_s").scalarMultiply(1000)), frame, epoch, mu);
        var solver = new NumericalPropagator(new ClassicalRungeKuttaIntegrator(number("integrator_step_s")));
        solver.setOrbitType(OrbitType.CARTESIAN);
        solver.setInitialState(new SpacecraftState(orbit).withMass(number("spacecraft_mass_kg")));
        solver.addForceModel(new J2OnlyPerturbation(mu,radius,number("j2"),frame));
        var atmosphere = new SimpleExponentialAtmosphere(new OneAxisEllipsoid(radius,0,rotating),
            number("atmosphere_reference_density_kg_m3"),1000*number("atmosphere_reference_altitude_km"),
            1000*number("atmosphere_scale_height_km"));
        var drag = new IsotropicDrag(number("spacecraft_drag_area_m2"),number("spacecraft_drag_coefficient"));
        var force = new DragForce(atmosphere,drag,false);
        force.getParametersDrivers().stream().filter(d -> d.getName().equals(DragSensitive.DRAG_COEFFICIENT))
            .findFirst().orElseThrow().setSelected(true);
        solver.addForceModel(force);
        var matrices = solver.setupMatricesComputation("stm",null,null);
        configure(solver, matrices);
        var generator = solver.getEphemerisGenerator();
        solver.propagate(epoch.shiftedBy(number("duration_s")));
        var ephemeris = generator.getGeneratedEphemeris();
        for (int i=0; i<=24; ++i) {
            double t = i * number("output_step_s");
            var state = ephemeris.propagate(epoch.shiftedBy(t));
            sample(out, t, state, matrices);
        }
    }
    void configure(NumericalPropagator solver, MatricesHarvester matrices) {}
    void sample(PrintWriter out, double t, SpacecraftState state, MatricesHarvester matrices) {
            var phi = matrices.getStateTransitionMatrix(state);
            var cd = matrices.getParametersJacobian(state);
            out.print(value("id") + "," + t);
            for (int r=0; r<6; ++r) {
                // Each Cartesian input and output scales by 1000, which cancels in Phi.
                for (int c=0; c<6; ++c) out.print("," + phi.getEntry(r,c));
                out.print("," + cd.getEntry(r,0)/1000);
            }
            out.println();
    }
    public static void main(String[] args) throws Exception {
        var properties = new Properties();
        try (var reader = Files.newBufferedReader(Path.of(args[0]))) { properties.load(reader); }
        try (var out = new PrintWriter(args[1])) {
            for (int i=1; i<=Integer.parseInt(properties.getProperty("case_count")); ++i)
                new GenerateMatrices(properties,i).write(out);
        }
    }
}
