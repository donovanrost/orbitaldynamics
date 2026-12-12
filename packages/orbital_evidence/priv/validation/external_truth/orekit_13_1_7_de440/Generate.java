import java.io.File;
import java.util.Locale;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.orekit.bodies.*;
import org.orekit.data.*;
import org.orekit.frames.*;
import org.orekit.time.*;
import org.orekit.utils.PVCoordinates;

public class Generate {
    public static void main(String[] args) {
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(new File(args[0])));
        System.out.println("scale,seconds,body,axes,x_km,y_km,z_km,vx_km_s,vy_km_s,vz_km_s");
        for (TimeScale scale : new TimeScale[]{TimeScalesFactory.getTDB(), TimeScalesFactory.getUTC()}) {
            AbsoluteDate origin = new AbsoluteDate(2000, 1, 1, 12, 0, 0.0, scale);
            for (int i = 0; i < 128; i++) {
                double t = 820497600.0 + i * 231123.125;
                AbsoluteDate date = new AbsoluteDate(origin, t, scale);
                for (CelestialBody body : new CelestialBody[]{CelestialBodyFactory.getSun(), CelestialBodyFactory.getMoon()}) {
                    for (Frame frame : new Frame[]{FramesFactory.getGCRF(), FramesFactory.getEME2000()}) {
                        PVCoordinates pv = body.getPVCoordinates(date, frame);
                        Vector3D r = pv.getPosition().scalarMultiply(0.001);
                        Vector3D v = pv.getVelocity().scalarMultiply(0.001);
                        System.out.printf(Locale.ROOT, "%s,%.3f,%s,%s,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g%n",
                            scale.getName(), t, body.getName(), frame.getName(),
                            r.getX(), r.getY(), r.getZ(), v.getX(), v.getY(), v.getZ());
                    }
                }
            }
        }
    }
}
