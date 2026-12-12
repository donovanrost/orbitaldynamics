import java.io.File;
import org.orekit.bodies.CelestialBodyFactory;
import org.orekit.data.DataContext;
import org.orekit.data.DirectoryCrawler;
import org.orekit.frames.FramesFactory;
import org.orekit.time.AbsoluteDate;
import org.orekit.time.TimeScalesFactory;

/** Monthly geometric geocentric EME2000 solar position in km; time is TDB. */
public class SolarReference {
    public static void main(String[] args) {
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(new File(args[0])));
        var tdb = TimeScalesFactory.getTDB();
        var origin = new AbsoluteDate(2000, 1, 1, 12, 0, 0, tdb);
        System.out.println("tdb_seconds,x_km,y_km,z_km");
        for (int i = 0; i <= 150 * 12; i++) {
            var date = new AbsoluteDate(1950 + i / 12, 1 + i % 12, 1, 0, 0, 0, tdb);
            var r = CelestialBodyFactory.getSun().getPosition(date, FramesFactory.getEME2000());
            System.out.printf(java.util.Locale.ROOT, "%.0f,%.6f,%.6f,%.6f%n",
                date.offsetFrom(origin, tdb), r.getX()/1000, r.getY()/1000, r.getZ()/1000);
        }
    }
}
