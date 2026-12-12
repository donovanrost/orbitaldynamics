import java.io.*;
import java.util.Arrays;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.hipparchus.ode.nonstiff.DormandPrince853Integrator;
import org.orekit.bodies.*;
import org.orekit.data.*;
import org.orekit.forces.radiation.*;
import org.orekit.frames.*;
import org.orekit.orbits.*;
import org.orekit.propagation.*;
import org.orekit.propagation.numerical.*;
import org.orekit.propagation.events.*;
import org.orekit.propagation.events.handlers.ContinueOnEvent;
import org.orekit.propagation.analytical.KeplerianPropagator;
import org.orekit.time.*;
import org.orekit.utils.*;

public class Generate {
    static final Frame FRAME = FramesFactory.getEME2000();
    static final double MU = 398600.4418e9, RADIUS = 6378136.3;
    static final double AU = 149597870700., PRESSURE = 1361./299792458.;
    static final double[] ZERO = new double[7];
    static SpacecraftState state(AbsoluteDate date, Vector3D r, Vector3D v) {
        return new SpacecraftState(new CartesianOrbit(new PVCoordinates(r,v), FRAME,date,MU)).withMass(100.);
    }
    static void vector(PrintWriter out, Vector3D v) {
        for (double component : v.toArray()) out.print("," + component/1000.);
    }
    public static void main(String[] args) throws Exception {
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(new File(args[0])));
        var tai = TimeScalesFactory.getTAI();
        var origin = new AbsoluteDate(2000,1,1,12,0,0,tai);
        var epoch = new AbsoluteDate(2026,3,20,12,0,0,tai);
        var eclipse = new AbsoluteDate(2026,8,12,17,46,0,TimeScalesFactory.getUTC());
        var sun = CelestialBodyFactory.getSun();
        var moon = CelestialBodyFactory.getMoon();
        var earth = new OneAxisEllipsoid(RADIUS,0,FRAME);
        var srp = new SolarRadiationPressure(AU,PRESSURE,sun,earth,new IsotropicRadiationSingleCoefficient(10.,1.3));
        srp.addOccultingBody(moon,Constants.MOON_EQUATORIAL_RADIUS);
        // Put the LEO observer on the shadow axis at maximum eclipse, on the sunward side of Earth.
        var mp = moon.getPosition(eclipse,FRAME);
        var axis = sun.getPosition(eclipse,FRAME).subtract(mp).normalize();
        var closest = mp.subtract(axis.scalarMultiply(mp.dotProduct(axis)));
        var lunar = closest.add(axis.scalarMultiply(Math.sqrt(7000000.*7000000.-closest.getNormSq())));
        var lv = lunar.crossProduct(Vector3D.PLUS_K).normalize().scalarMultiply(Math.sqrt(MU/lunar.getNorm()));
        var unit = sun.getPosition(epoch,FRAME).normalize();
        var side = unit.orthogonal();
        try (var out = new PrintWriter(args[1]+"/spots.csv")) {
            for(int i=0;i<6;i++){
                var date = i==3 || i==4 ? eclipse : epoch;
                var r = switch(i) {
                    case 0 -> unit.scalarMultiply(7000e3);
                    case 1 -> unit.scalarMultiply(-7000e3);
                    case 2 -> unit.scalarMultiply(-7000e3).add(side.scalarMultiply(RADIUS));
                    case 3 -> lunar.add(axis.orthogonal().scalarMultiply(Math.copySign(1500e3,lunar.dotProduct(axis.orthogonal()))));
                    case 4 -> lunar;
                    default -> {
                        var m = moon.getPosition(epoch,FRAME);
                        var line = sun.getPosition(epoch,FRAME).subtract(m).normalize();
                        yield m.subtract(line.scalarMultiply(410e6)).add(line.orthogonal().scalarMultiply(10000));
                    }
                };
                var s = state(date,r,r.orthogonal().scalarMultiply(7500));
                out.print(i+","+date.durationFrom(origin)); vector(out,r);
                vector(out,srp.acceleration(s,srp.getParameters(date)));
                vector(out,sun.getPosition(date,FRAME)); vector(out,moon.getPosition(date,FRAME)); out.println();
            }
        }
        try(var out = new PrintWriter(args[1]+"/contacts.csv")){
            var s = state(eclipse,lunar,lv);
            var orbit = new KeplerianPropagator(s.getOrbit());
            var start = eclipse.shiftedBy(-1800);
            var initial = orbit.propagate(start);
            for(boolean fromMoon : new boolean[]{false,true}) for(boolean inner : new boolean[]{false,true}){
                var body = fromMoon ? new OneAxisEllipsoid(Constants.MOON_EQUATORIAL_RADIUS,0,moon.getBodyOrientedFrame()) : earth;
                var det = new EclipseDetector(sun,Constants.SUN_RADIUS,body).withMaxCheck(5).withThreshold(1e-8);
                det = (inner ? det.withUmbra() : det.withPenumbra()).withHandler(new ContinueOnEvent());
                var logs = new EventsLogger();
                var prop = new KeplerianPropagator(initial.getOrbit());
                prop.addEventDetector(logs.monitorDetector(det));
                prop.propagate(start,eclipse.shiftedBy(4200));
                for(var e : logs.getLoggedEvents()){
                    out.print(fromMoon+","+inner+","+e.isIncreasing()+","+start.durationFrom(origin)+","+e.getDate().durationFrom(start));
                    vector(out,initial.getPosition()); vector(out,initial.getVelocity()); out.println();
                }
            }
        }
        double[][] rs={{6778.137,100,51},{42164,0,0},{7000,0,0}};
        double[][] vs={{-.3,7.6,.81},{0,3.074,.03},{0,4.45,8.89}};
        try(var out = new PrintWriter(args[1]+"/arcs.csv")){
            for(int i=0;i<3;i++) for(boolean on : new boolean[]{false,true}) for(int factor : new int[]{1,2,15}){
                int cap = (i==0?30:120)/factor;
                int duration = (i==0?1:7)*86400;
                double[] abs = {1e-6,1e-6,1e-6,1e-9,1e-9,1e-9,1e-6};
                double[] rel = new double[7]; Arrays.fill(rel,1e-14);
                var ode = new DormandPrince853Integrator(1e-5,cap,abs,rel);
                var prop = new NumericalPropagator(ode); prop.setOrbitType(OrbitType.CARTESIAN);
                var initial = state(epoch,new Vector3D(rs[i]).scalarMultiply(1000),new Vector3D(vs[i]).scalarMultiply(1000));
                prop.setInitialState(initial); if(on) prop.addForceModel(srp);
                var s = prop.propagate(epoch.shiftedBy(duration));
                out.print(i+","+on+","+cap+","+epoch.durationFrom(origin)+","+duration);
                vector(out,initial.getPosition()); vector(out,initial.getVelocity());
                vector(out,s.getPosition()); vector(out,s.getVelocity()); out.println();
            }
        }
    }
}
