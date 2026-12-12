import java.io.*;
import java.nio.file.*;
import java.util.*;
import org.hipparchus.CalculusFieldElement;
import org.hipparchus.geometry.euclidean.threed.*;
import org.hipparchus.optim.nonlinear.vector.leastsquares.GaussNewtonOptimizer;
import org.hipparchus.linear.QRDecomposer;
import org.orekit.estimation.leastsquares.BatchLSEstimator;
import org.orekit.estimation.measurements.*;
import org.orekit.propagation.conversion.*;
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

/** Fit simulated onboard PV in EME2000. All CSV outputs use km, km/s and dimensionless Cd. */
public class BatchReference {
    final Properties inputs;
    final String prefix;
    BatchReference(Properties inputs, int index) {
        this.inputs = inputs;
        prefix = "case." + index + ".";
    }
    String value(String key) { return inputs.getProperty(prefix + key); }
    double number(String key) { return Double.parseDouble(value(key)); }
    Vector3D vector(String key) {
        return new Vector3D(Arrays.stream(value(key).split(",")).mapToDouble(Double::parseDouble).toArray());
    }
    NumericalPropagatorBuilder builder(boolean trial) {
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
        if (trial) {
            var pv = orbit.getPVCoordinates();
            orbit = new CartesianOrbit(new PVCoordinates(pv.getPosition().add(new Vector3D(1000,0,0)),
                pv.getVelocity().add(new Vector3D(0,1,0))), frame, epoch, mu);
        }
        var solver = new NumericalPropagatorBuilder(orbit, new DormandPrince853IntegratorBuilder(1e-5, 10, 1e-6),
            PositionAngleType.TRUE, 1000);
        solver.setMass(number("spacecraft_mass_kg"));
        solver.addForceModel(new J2OnlyPerturbation(mu,radius,number("j2"),frame));
        var atmosphere = new SimpleExponentialAtmosphere(new OneAxisEllipsoid(radius,0,rotating),
            number("atmosphere_reference_density_kg_m3"),1000*number("atmosphere_reference_altitude_km"),
            1000*number("atmosphere_scale_height_km"));
        var drag = new IsotropicDrag(number("spacecraft_drag_area_m2"),trial ? 2.0 : number("spacecraft_drag_coefficient"));
        var force = new DragForce(atmosphere,drag,false);
        force.getParametersDrivers().stream().filter(d -> d.getName().equals(DragSensitive.DRAG_COEFFICIENT))
            .findFirst().orElseThrow().setSelected(true);
        solver.addForceModel(force);
        return solver;
    }

    void write(Path dir) throws Exception {
        var truth = builder(false).buildPropagator();
        var epoch = truth.getInitialState().getDate();
        var estimator = new BatchLSEstimator(new GaussNewtonOptimizer(new QRDecomposer(1e-14), false), builder(true));
        estimator.setMaxEvaluations(30);
        estimator.setMaxIterations(20);
        estimator.setParametersConvergenceThreshold(1e-9);
        var random = new Random(17521L);
        var satellite = new ObservableSatellite(0);
        try (var out = new PrintWriter(dir.resolve("observations.csv").toFile())) {
            for (int i=0; i<=24; ++i) {
                double t = i * number("output_step_s");
                var date = epoch.shiftedBy(t);
                var pv = truth.propagate(date).getPVCoordinates();
                var values = new double[6];
                out.print(t);
                for (int j=0; j<6; ++j) {
                    double nominal = (j<3 ? pv.getPosition() : pv.getVelocity()).toArray()[j%3];
                    values[j] = nominal + random.nextGaussian() * (j<3 ? 3.0 : 0.015);
                    out.print("," + values[j]/1000);
                }
                out.println();
                estimator.addMeasurement(new PV(date, new Vector3D(values[0],values[1],values[2]),
                    new Vector3D(values[3],values[4],values[5]),3.0,0.015,1,satellite));
            }
        }
        var fitted = estimator.estimate()[0].getInitialState().getPVCoordinates();
        var cov = estimator.getPhysicalCovariances(1e-14);
        try (var out = new PrintWriter(dir.resolve("fit.csv").toFile())) {
            for (double v : fitted.getPosition().toArray()) out.print(v/1000 + ",");
            for (double v : fitted.getVelocity().toArray()) out.print(v/1000 + ",");
            out.println(estimator.getPropagatorParametersDrivers(true).getDrivers().get(0).getValue());
            for (int i=0;i<7;++i) {
                for (int j=0;j<7;++j) {
                    if (j>0) out.print(",");
                    out.print(cov.getEntry(i,j)/((i<6?1000.:1)*(j<6?1000.:1)));
                }
                out.println();
            }
            out.println(estimator.getOptimum().getRMS());
        }
    }
    public static void main(String[] args) throws Exception {
        var properties = new Properties();
        try (var reader = Files.newBufferedReader(Path.of(args[0]))) { properties.load(reader); }
        new BatchReference(properties,1).write(Path.of(args[1]));
    }
}
