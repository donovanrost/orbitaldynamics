import java.io.*;
import java.nio.file.*;
import java.util.*;
import org.hipparchus.linear.*;
import org.orekit.frames.*;
import org.orekit.data.*;
import org.orekit.time.*;
import org.orekit.utils.*;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.orekit.orbits.*;
import org.orekit.propagation.*;
import org.orekit.propagation.numerical.NumericalPropagator;

/** Independent Cartesian, augmented Cd and local covariance references, in SI. */
public class GenerateCovariance extends GenerateMatrices {
    StateCovarianceMatrixProvider provider;
    final RealMatrix prior;
    GenerateCovariance(Properties inputs, int index) {
        super(inputs, index);
        var g = MatrixUtils.createRealDiagonalMatrix(new double[]{10,18,7,.012,.009,.006,.08});
        g.setEntry(1,0,3.0);
        g.setEntry(3,1,.004);
        g.setEntry(6,0,.02);
        prior = g.multiplyTransposed(g);
    }
    @Override void configure(NumericalPropagator solver, MatricesHarvester matrices) {
        var s = solver.getInitialState();
        var c = new StateCovariance(prior.getSubMatrix(0,5,0,5), s.getDate(), s.getFrame(),
                                    OrbitType.CARTESIAN, PositionAngleType.MEAN);
        provider = new StateCovarianceMatrixProvider("cov", "stm", matrices, c);
        solver.addAdditionalDataProvider(provider);
    }
    @Override void sample(PrintWriter out, double t, SpacecraftState s, MatricesHarvester matrices) {
        var psi = MatrixUtils.createRealIdentityMatrix(7);
        psi.setSubMatrix(matrices.getStateTransitionMatrix(s).getData(),0,0);
        psi.setSubMatrix(matrices.getParametersJacobian(s).getData(),0,6);
        var c = provider.getStateCovariance(s);
        out.print(value("id") + "," + t);
        for (double a : s.getPVCoordinates().getAcceleration().toArray()) out.print("," + a/1000);
        write(out,c.getMatrix());
        write(out,psi.multiply(prior).multiplyTransposed(psi));
        for (var lof : List.of(LOFType.QSW, LOFType.QSW_INERTIAL, LOFType.VNC, LOFType.TNW)) {
            write(out,c.changeCovarianceFrame(s.getOrbit(),lof).getMatrix());
        }
        out.println();
    }
    static void write(PrintWriter out, RealMatrix p) {
        for (int i=0;i<p.getRowDimension();i++) {
            for (int j=0;j<=i;j++) out.print("," + p.getEntry(i,j)/((i<6?1000.:1.)*(j<6?1000.:1.)));
        }
    }
    static void fixedReference(Path eop, Path target) throws Exception {
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(eop.toFile()));
        TimeScalesFactory.addUTCTAIOffsetsLoader(() -> List.of(new OffsetModel(new DateComponents(2017,1,1),37)));
        var date = new AbsoluteDate(2024,4,12,12,0,0,TimeScalesFactory.getUTC());
        var base = FramesFactory.getEME2000();
        var fixed = FramesFactory.getITRF(IERSConventions.IERS_2010,true);
        var seed = MatrixUtils.createRealDiagonalMatrix(new double[]{100,324,49,.000144,.000081,.000036});
        try (var out = new PrintWriter(Files.newBufferedWriter(target))) {
            for (int t=0;t<=7200;t+=300) {
                var epoch=date.shiftedBy(t);
                var orbit = new CartesianOrbit(new PVCoordinates(new Vector3D(7000000,0,0),
                    new Vector3D(0,7500,0)),base,epoch,3.986004418e14);
                var c = new StateCovariance(seed,epoch,base,OrbitType.CARTESIAN,PositionAngleType.MEAN);
                out.print(t);
                write(out,c.changeCovarianceFrame(orbit,fixed).getMatrix());
                out.println();
            }
        }
    }
    public static void main(String[] args) throws Exception {
        fixedReference(Path.of(args[2]), Path.of(args[3]));
        var p = new Properties();
        try (var r=Files.newBufferedReader(Path.of(args[0]))) { p.load(r); }
        try (var out=new PrintWriter(args[1])) {
            for (int i=1;i<=Integer.parseInt(p.getProperty("case_count"));i++)
                new GenerateCovariance(p,i).write(out);
        }
    }
}
