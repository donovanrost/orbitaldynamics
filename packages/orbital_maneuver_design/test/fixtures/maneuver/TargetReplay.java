import java.util.Locale;

/** Replay a solved duration against the shared Orekit J2 + drag reference. */
public class TargetReplay {
    public static void main(String[] args) {
        double duration = Double.parseDouble(args[0]);
        var propagator = BurnReference.propagator("finite", 0, duration - 180, 0);
        var state = propagator.propagate(BurnReference.EPOCH.shiftedBy(1800));
        var pv = state.getPVCoordinates(BurnReference.FRAME);
        System.out.println("duration_s,x_km,y_km,z_km,vx_km_s,vy_km_s,vz_km_s,a_km,mass_kg");
        System.out.printf(Locale.ROOT, "%.17g", duration);
        for (var vector : new double[][]{pv.getPosition().toArray(), pv.getVelocity().toArray()})
            for (double component : vector) System.out.printf(Locale.ROOT, ",%.17g", component / 1000);
        System.out.printf(Locale.ROOT,",%.17g,%.17g%n",state.getOrbit().getA()/1000,state.getMass());
    }
}
