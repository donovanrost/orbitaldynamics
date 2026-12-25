import java.io.File;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Locale;

import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.hipparchus.ode.nonstiff.DormandPrince853Integrator;
import org.orekit.bodies.*;
import org.orekit.data.*;
import org.orekit.forces.drag.*;
import org.orekit.forces.gravity.*;
import org.orekit.forces.gravity.potential.*;
import org.orekit.forces.radiation.*;
import org.orekit.frames.*;
import org.orekit.models.earth.atmosphere.SimpleExponentialAtmosphere;
import org.orekit.orbits.*;
import org.orekit.propagation.*;
import org.orekit.propagation.numerical.NumericalPropagator;
import org.orekit.time.*;
import org.orekit.utils.*;

/** Independent Cartesian replay of the exported RTN impulses. All propagation uses SI units. */
public class StationReplay {
    static final Frame FRAME = FramesFactory.getEME2000();
    static final double MU = 3.986004418e14, R = 6378136.3, OMEGA = 7.292115e-5;
    static final AbsoluteDate ORIGIN = new AbsoluteDate(2000,1,1,12,0,0,TimeScalesFactory.getTAI());
    static final AbsoluteDate START = ORIGIN.shiftedBy(820497600.);
    public static void main(String[] args) throws Exception {
        Locale.setDefault(Locale.ROOT);
        boolean geo = args[0].equals("geo");
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(new File(args[1])));
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(new File(args[2])));
        double slot = Math.toRadians(35);
        Frame body = GravityReference.rotating(START.shiftedBy(geo ? slot/OMEGA : 0));
        var earth = new OneAxisEllipsoid(R, 0, body);
        double[] abs = {1e-5,1e-5,1e-5,1e-8,1e-8,1e-8,1e-9};
        double[] rel = {1e-13,1e-13,1e-13,1e-13,1e-13,1e-13,1e-13};
        var prop = new NumericalPropagator(new DormandPrince853Integrator(1e-6,geo ? 300 : 45,abs,rel));
        prop.setOrbitType(OrbitType.CARTESIAN);
        double radius = geo ? 42164170 : 6778136.3;
        var pv = new PVCoordinates(new Vector3D(radius,0,0),new Vector3D(0,Math.sqrt(MU/radius),0));
        double modelMu = MU;
        if (geo) {
            GravityFieldFactory.clearPotentialCoefficientsReaders();
            GravityFieldFactory.addPotentialCoefficientsReader(new ICGEMFormatReader("goce20.gfc",false));
            var field = GravityFieldFactory.getNormalizedProvider(4,4);
            modelMu = field.getMu();
            prop.addForceModel(new HolmesFeatherstoneAttractionModel(body,field));
            var sun = CelestialBodyFactory.getSun();
            var moon = CelestialBodyFactory.getMoon();
            prop.addForceModel(new ThirdBodyAttraction(sun,sun.getName(),132712440041.27942e9));
            prop.addForceModel(new ThirdBodyAttraction(moon,moon.getName(),4902.8001184575496e9));
            var srp = new SolarRadiationPressure(149597870700.,1361./299792458.,sun,earth,new IsotropicRadiationSingleCoefficient(0.5,1.3));
            srp.addOccultingBody(moon,Constants.MOON_EQUATORIAL_RADIUS);
            prop.addForceModel(srp);
        } else {
            prop.addForceModel(new J2OnlyPerturbation(MU,R,0.00108262668,FRAME));
            prop.addForceModel(new DragForce(new SimpleExponentialAtmosphere(earth,3.89e-12,400000,60000),new IsotropicDrag(0.2,2.2),false));
        }
        var initial = new SpacecraftState(new CartesianOrbit(pv,FRAME,START,modelMu)).withMass(50);
        var rows = new ArrayList<>(Files.readAllLines(Path.of(args[3])));
        rows.add((820497600.+(geo?90:30)*86400.)+",0,0,0,300");
        double peakLon=0,peakLat=0,lo=Double.POSITIVE_INFINITY,hi=0;
        double period = 2*Math.PI*Math.sqrt(radius*radius*radius/MU);
        double next=0, sum=0; int j=0;
        for (String line : rows) {
            String[] b=line.split(",");
            AbsoluteDate end=ORIGIN.shiftedBy(Double.parseDouble(b[0]));
            prop.setInitialState(initial);
            var gen=prop.getEphemerisGenerator();
            var s=prop.propagate(end);
            var arc=gen.getGeneratedEphemeris();
            while (next<=end.durationFrom(START)) {
                var sample=arc.propagate(START.shiftedBy(next));
                if (geo) {
                    var r=sample.getPosition(body);
                    peakLon=Math.max(peakLon,Math.abs(Math.IEEEremainder(r.getAlpha()-slot,2*Math.PI)));
                    peakLat=Math.max(peakLat,Math.abs(r.getDelta()));
                    next+=300;
                } else {
                    double a=sample.getOrbit().getA()/1000;
                    sum+= (j==0 || j==64 ? 0.5 : 1)*a;
                    if (++j==65) {
                        lo=Math.min(lo,sum/64); hi=Math.max(hi,sum/64); sum=0.5*a; j=1;
                    }
                    next+=period/64;
                }
            }
            var r=s.getPosition();
            var v=s.getVelocity();
            var radial=r.normalize();
            var normal=r.crossProduct(v).normalize();
            var dv=new Vector3D(Double.parseDouble(b[1])*1000,radial,Double.parseDouble(b[2])*1000,normal.crossProduct(radial),Double.parseDouble(b[3])*1000,normal);
            pv=new PVCoordinates(r,v.add(dv));
            initial=new SpacecraftState(new CartesianOrbit(pv,FRAME,end,modelMu)).withMass(s.getMass()*Math.exp(-dv.getNorm()/(9.80665*Double.parseDouble(b[4]))));
            System.out.print(b[0]);
            for (double val:r.toArray()) System.out.print(","+val/1000);
            System.out.println();
        }
        if (geo) {
            System.out.printf("max_abs_lon_lat_deg,%.10f,%.10f%n", Math.toDegrees(peakLon), Math.toDegrees(peakLat));
        } else {
            System.out.printf("min_max_mean_a_km,%.10f,%.10f%n", lo, hi);
        }
    }
}
