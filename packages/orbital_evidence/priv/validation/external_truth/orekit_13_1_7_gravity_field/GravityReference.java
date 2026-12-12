import java.io.*;
import java.nio.file.*;
import java.util.*;
import org.hipparchus.CalculusFieldElement;
import org.hipparchus.analysis.differentiation.Gradient;
import org.hipparchus.geometry.euclidean.threed.*;
import org.hipparchus.ode.nonstiff.DormandPrince853Integrator;
import org.orekit.data.*;
import org.orekit.forces.gravity.*;
import org.orekit.forces.gravity.potential.*;
import org.orekit.frames.*;
import org.orekit.orbits.*;
import org.orekit.propagation.*;
import org.orekit.propagation.numerical.NumericalPropagator;
import org.orekit.time.*;
import org.orekit.utils.*;

public class GravityReference {
    static final double MU = 3.986004415e14;
    static final Frame FRAME = FramesFactory.getEME2000();
    static Frame rotating(AbsoluteDate epoch) {
        var spin = new Transform(epoch, Rotation.IDENTITY, new Vector3D(0,0,7.292115e-5));
        return new Frame(FRAME, new TransformProvider() {
            public Transform getTransform(AbsoluteDate t) { return spin.shiftedBy(t.durationFrom(epoch)); }
            public <T extends CalculusFieldElement<T>> FieldTransform<T> getTransform(FieldAbsoluteDate<T> t) {
                return new FieldTransform<>(t.getField(),spin).shiftedBy(t.durationFrom(epoch));
            }
        },"uniform", false);
    }
    static void spots(PrintWriter out,String label,HolmesFeatherstoneAttractionModel field,AbsoluteDate epoch) {
        for(double r: new double[]{6800e3,20200e3,42164e3}) for(double lat: new double[]{-89.9999,-60,-30,0,30,60,89.9999}) {
            double phi = Math.toRadians(lat), lon = Math.toRadians(17+lat);
            double[] xyz = {r*Math.cos(phi)*Math.cos(lon), r*Math.cos(phi)*Math.sin(lon), r*Math.sin(phi)};
            var p = new FieldVector3D<>(Gradient.variable(3,0,xyz[0]),Gradient.variable(3,1,xyz[1]),Gradient.variable(3,2,xyz[2]));
            Gradient gm = Gradient.constant(3,MU);
            var acceleration = field.gradient(new FieldAbsoluteDate<>(gm.getField(),epoch),p,gm);
            out.print(label);
            for(double x: xyz) out.print(","+x/1000);
            for(Gradient a: acceleration) out.print(","+a.getValue()/1000);
            for(Gradient a: acceleration) for(double d: a.getGradient()) out.print(","+d);
            out.println();
        }
    }
    static void orbit(PrintWriter out,double maxStep,int n,String frameName,HolmesFeatherstoneAttractionModel field,AbsoluteDate epoch) {
        double[] abs = {1e-6,1e-6,1e-6,1e-9,1e-9,1e-9,1e-6};
        double[] rel = {1e-14,1e-14,1e-14,1e-14,1e-14,1e-14,1e-14};
        var prop = new NumericalPropagator(new DormandPrince853Integrator(0.0001,maxStep,abs,rel));
        prop.setOrbitType(OrbitType.CARTESIAN);
        var pv = new PVCoordinates(new Vector3D(6778137,100000,51000),new Vector3D(-300,7600,810));
        prop.setInitialState(new SpacecraftState(new CartesianOrbit(pv,FRAME,epoch,MU)));
        prop.addForceModel(field);
        var matrices = n==20 ? prop.setupMatricesComputation("stm",null,null) : null;
        var generator = prop.getEphemerisGenerator();
        prop.propagate(epoch.shiftedBy(21600));
        var ephem = generator.getGeneratedEphemeris();
        for(int t=0;t<=21600;t+=1800) {
            var state = ephem.propagate(epoch.shiftedBy(t));
            out.print(n+","+frameName+","+t);
            for(double x: state.getPosition().toArray()) out.print(","+x/1000);
            for(double x: state.getVelocity().toArray()) out.print(","+x/1000);
            if(matrices!=null) for(double[] row: matrices.getStateTransitionMatrix(state).getData())
                for(double x: row) out.print(","+x);
            out.println();
        }
    }
    public static void main(String[] args) throws Exception {
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(new File(args[0])));
        TimeScalesFactory.addUTCTAIOffsetsLoader(() -> List.of(new OffsetModel(new DateComponents(2017,1,1),37)));
        var epoch = new AbsoluteDate("2024-04-12T12:00:00",TimeScalesFactory.getUTC());
        GravityFieldFactory.addPotentialCoefficientsReader(new ICGEMFormatReader("synthetic.gfc",false));
        try(var s = new PrintWriter(args[1]); var o = new PrintWriter(args[2]); var tight = new PrintWriter(args[3])) {
            for(int n: new int[]{20,70,120}) {
                var provider = GravityFieldFactory.getNormalizedProvider(n,n);
                var field = new HolmesFeatherstoneAttractionModel(rotating(epoch),provider);
                spots(s,Integer.toString(n),field,epoch);
                if(n<=70) orbit(o,30,n,"uniform",field,epoch);
                if(n==70) {
                    var iers = new HolmesFeatherstoneAttractionModel(FramesFactory.getITRF(IERSConventions.IERS_2010,true),provider);
                    orbit(o,30,n,"iers",iers,epoch);
                    orbit(tight,10,n,"uniform",field,epoch);
                    orbit(tight,10,n,"iers",iers,epoch);
                }
            }
            GravityFieldFactory.clearPotentialCoefficientsReaders();
            GravityFieldFactory.addPotentialCoefficientsReader(new ICGEMFormatReader("goce20.gfc",false));
            var goce = GravityFieldFactory.getNormalizedProvider(20,20);
            spots(s,"goce",new HolmesFeatherstoneAttractionModel(FRAME,goce),epoch);
        }
    }
}
