import java.io.File;
import java.io.PrintWriter;
import java.util.List;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.hipparchus.linear.*;
import org.orekit.bodies.*;
import org.orekit.data.*;
import org.orekit.estimation.measurements.*;
import org.orekit.estimation.sequential.*;
import org.orekit.frames.*;
import org.orekit.orbits.*;
import org.orekit.propagation.SpacecraftState;
import org.orekit.propagation.conversion.*;
import org.orekit.time.*;
import org.orekit.utils.*;

/** Two-body truth and a perturbed Cartesian prior. Emit SI observations and SI covariance. */
public class SequentialReference {
    static void row(PrintWriter out, String kind, double t, double[] observation,
                    RealVector state, RealMatrix covariance) {
        out.print(kind + "," + t + "," + observation.length);
        for (double v : observation) out.print("," + v);
        for (double v : state.toArray()) out.print("," + v);
        for (double[] r : covariance.getData()) for (double v : r) out.print("," + v);
        out.println();
    }

    public static void main(String[] args) throws Exception {
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(new File(args[0])));
        TimeScalesFactory.addUTCTAIOffsetsLoader(() -> List.of(new OffsetModel(new DateComponents(2017,1,1),37)));
        AbsoluteDate epoch = new AbsoluteDate("2024-04-12T12:00:00", TimeScalesFactory.getUTC());
        Frame frame = FramesFactory.getEME2000();
        Frame fixed = FramesFactory.getITRF(IERSConventions.IERS_2010,true);
        var earth = new OneAxisEllipsoid(Constants.WGS84_EARTH_EQUATORIAL_RADIUS,Constants.WGS84_EARTH_FLATTENING,fixed);
        var topo = new TopocentricFrame(earth,new GeodeticPoint(Math.toRadians(-55),Math.toRadians(24),1000),"station");
        var station = new GroundStation(topo);
        for (var driver : List.of(station.getPrimeMeridianOffsetDriver(),station.getPolarOffsetXDriver(),
                station.getPolarOffsetYDriver(),station.getClockOffsetDriver())) driver.setReferenceDate(epoch);
        var tr = topo.getTransformTo(frame,epoch);
        var p = tr.transformPosition(new Vector3D(8e6,10e6,34e6));
        var v = tr.transformVector(new Vector3D(2300,1700,-600));
        double mu = 3.986004418e14;
        var orbit = new CartesianOrbit(new PVCoordinates(p,v),frame,epoch,mu);
        var trial = new CartesianOrbit(new PVCoordinates(p.add(new Vector3D(1,-2,3)),v),frame,epoch,mu);
        var satellite = new ObservableSatellite(0);
        double dt = 30, q = 1e-6;
        var prior = MatrixUtils.createRealDiagonalMatrix(new double[]{100,100,100,.01,.01,.01});
        var noise = MatrixUtils.createRealMatrix(6,6);
        for (int j=0;j<3;j++) {
            noise.setEntry(j,j,q*dt*dt*dt/3);
            noise.setEntry(j,j+3,q*dt*dt/2);
            noise.setEntry(j+3,j,q*dt*dt/2);
            noise.setEntry(j+3,j+3,q*dt);
        }
        try (var out = new PrintWriter(args[1])) {
            for (String mode : List.of("pv","station")) {
                var builder = new NumericalPropagatorBuilder(trial,new DormandPrince853IntegratorBuilder(1e-5,10,1e-6),
                                                           PositionAngleType.TRUE,1000);
                var filter = new KalmanEstimatorBuilder().addPropagationConfiguration(builder,
                             new ConstantProcessNoise(prior,noise)).build();
                var smoother = new RtsSmoother(filter);
                filter.setObserver(smoother);
                row(out,mode+"-prior",0,new double[0],filter.getPhysicalEstimatedState(),prior);
                for (int i=1;i<=8;i++) {
                    var truth = new SpacecraftState(orbit.shiftedBy(i*dt));
                    var date = truth.getDate();
                    ObservedMeasurement<?> obs;
                    if (mode.equals("pv")) {
                        obs = new PV(date,truth.getPosition(),truth.getVelocity(),3,.015,1,satellite);
                    } else if (i%2==1) {
                        var proto = new Range(station,true,date,0,3,1,satellite);
                        double y = proto.estimateWithoutDerivatives(new SpacecraftState[]{truth}).getEstimatedValue()[0];
                        obs = new Range(station,true,date,y,3,1,satellite);
                    } else {
                        var proto = new RangeRate(station,date,0,.015,1,true,satellite);
                        double y = proto.estimateWithoutDerivatives(new SpacecraftState[]{truth}).getEstimatedValue()[0];
                        obs = new RangeRate(station,date,y,.015,1,true,satellite);
                    }
                    filter.estimationStep(obs);
                    row(out,mode,i*dt,obs.getObservedValue(),filter.getPhysicalEstimatedState(),
                        filter.getPhysicalEstimatedCovarianceMatrix());
                }
                if (mode.equals("pv")) for (var est : smoother.backwardsSmooth()) {
                    row(out,"smooth",est.getDate().durationFrom(epoch),new double[0],est.getState(),est.getCovarianceMatrix());
                }
            }
        }
    }
}
