import java.io.*;
import java.util.Arrays;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.hipparchus.ode.nonstiff.DormandPrince853Integrator;
import org.orekit.bodies.*;
import org.orekit.data.*;
import org.orekit.forces.gravity.*;
import org.orekit.forces.gravity.potential.*;
import org.orekit.frames.*;
import org.orekit.orbits.*;
import org.orekit.propagation.*;
import org.orekit.propagation.numerical.NumericalPropagator;
import org.orekit.time.*;
import org.orekit.utils.PVCoordinates;

public class Generate {
    static final Frame FRAME = FramesFactory.getEME2000();
    static final AbsoluteDate EPOCH = new AbsoluteDate(2000,1,1,12,0,0,TimeScalesFactory.getTAI()).shiftedBy(820497600);
    static final double EARTH = 398600.4418e9;
    static final double[] GM = {132712440041.27942e9, 4902.8001184575496e9, 126712764.09999998e9};
    static final double[][] R = {{6778.137,100,51}, {42164,0,0}, {7000,0,0}, {146000,126000,53000}};
    static final double[][] V = {{-0.3,7.6,0.81}, {0,3.074,0.03}, {0,4.45,8.89}, {0,1,0}};

    static SpacecraftState state(int i, AbsoluteDate date, double mu) {
        var pv = new PVCoordinates(new Vector3D(R[i]).scalarMultiply(1000), new Vector3D(V[i]).scalarMultiply(1000));
        return new SpacecraftState(new CartesianOrbit(pv, FRAME, date, mu));
    }
    static void vector(PrintWriter out, Vector3D x) {
        for (double v : x.toArray()) out.print("," + v / 1000);
    }
    public static void main(String[] args) throws Exception {
        var data = DataContext.getDefault().getDataProvidersManager();
        data.addProvider(new DirectoryCrawler(new File(args[0])));
        data.addProvider(new DirectoryCrawler(new File(args[1])));
        GravityFieldFactory.addPotentialCoefficientsReader(new ICGEMFormatReader("goce20.gfc", false));
        var field = GravityFieldFactory.getNormalizedProvider(20,20);
        var bodies = new CelestialBody[]{CelestialBodyFactory.getSun(),CelestialBodyFactory.getMoon(),CelestialBodyFactory.getJupiter()};
        var third = new ThirdBodyAttraction[3];
        for (int j=0;j<3;j++) third[j]=new ThirdBodyAttraction(bodies[j], bodies[j].getName(), GM[j]);
        try (var spots = new PrintWriter(args[2]+"/spots.csv"); var arcs = new PrintWriter(args[2]+"/arcs.csv")) {
            for (int dt : new int[]{0,86400,604800}) for (int i=0;i<R.length;i++) for(int j=0;j<3;j++) {
                var s = state(i,EPOCH.shiftedBy(dt),EARTH);
                spots.print(dt+","+i+","+j);
                vector(spots,third[j].acceleration(s,new double[]{GM[j]}));
                spots.println();
            }
            for(int i=0;i<3;i++) for(int on=0;on<=1;on++) for(int factor : new int[]{1,2}) {
                int duration = (i==0 ? 1 : 7)*86400;
                int cap = (i==0 ? 30 : 120)/factor;
                double[] abs = {1e-6,1e-6,1e-6,1e-9,1e-9,1e-9,1e-6};
                double[] rel = new double[7];
                Arrays.fill(rel,1e-14);
                var integrator = new DormandPrince853Integrator(.0001,cap,abs,rel);
                var prop = new NumericalPropagator(integrator);
                prop.setOrbitType(OrbitType.CARTESIAN);
                prop.setInitialState(state(i,EPOCH,i==0 ? field.getMu() : EARTH));
                if (i==0) prop.addForceModel(new HolmesFeatherstoneAttractionModel(FRAME,field));
                else prop.addForceModel(new J2OnlyPerturbation(EARTH,6378136.3,1.08262668e-3,FRAME));
                if (on==1) { prop.addForceModel(third[0]); prop.addForceModel(third[1]); }
                var stm = i==1 && on==1 ? prop.setupMatricesComputation("stm",null,null) : null;
                for (int dt : new int[]{0,duration/2,duration}) {
                    var s = prop.propagate(EPOCH.shiftedBy(dt));
                    arcs.print(i+","+on+","+cap+","+dt+","+integrator.getEvaluations());
                    vector(arcs,s.getPosition()); vector(arcs,s.getVelocity());
                    if (stm!=null) for (double[] row : stm.getStateTransitionMatrix(s).getData())
                        for (double entry : row) arcs.print(","+entry);
                    arcs.println();
                }
            }
        }
    }
}
