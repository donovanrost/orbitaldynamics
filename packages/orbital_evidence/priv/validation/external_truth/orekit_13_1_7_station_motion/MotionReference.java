import java.io.*;
import java.util.List;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.orekit.bodies.*;
import org.orekit.data.*;
import org.orekit.frames.*;
import org.orekit.models.earth.displacement.*;
import org.orekit.time.*;
import org.orekit.utils.*;

/** Independent ITRF displacements in metres. Uses the argument and table
 * substitution described in Orekit 13.1.7 TidalDisplacementTest. */
public class MotionReference {
    static final IERSConventions IERS = IERSConventions.IERS_2010;

    static PVCoordinatesProvider fixed(double x, double y, double z) {
        Vector3D p = new Vector3D(x, y, z);
        return (date, frame) -> new TimeStampedPVCoordinates(date, p, Vector3D.ZERO, Vector3D.ZERO);
    }

    static BodiesElements step2(BodiesElements ref, double hour) {
        double t = ref.getTC();
        double s = 218.31664563 + t*(481267.88194 + t*(-0.0014663889 + t*0.00000185139));
        double tau = 15*hour + 280.4606184 + t*(36000.7700536 + t*(0.00038793 - t*0.0000000258)) - s;
        s += t*(1.396971278 + t*(0.000308889 + t*(0.000000021 + t*0.000000007)));
        double h = 280.46645 + t*(36000.7697489 + t*(0.00030322222 + t*(0.000000020 - t*0.00000000654)));
        double p = 83.35324312 + t*(4069.01363525 + t*(-0.01032172222 + t*(-0.0000124991 + t*0.00000005263)));
        double n = 234.95544499 + t*(1934.13626197 + t*(-0.00207561111 + t*(-0.00000213944 + t*0.00000001650)));
        double ps = 282.93734098 + t*(1.71945766667 + t*(0.00045688889 + t*(-0.00000001778 - t*0.00000000334)));
        // Only the six lunar/solar angles enter the displacement series.
        return new BodiesElements(ref.getDate(), t, Math.toRadians(tau+s),0,
            Math.toRadians(s-p),0, Math.toRadians(h-ps),0, Math.toRadians(s+n),0,
            Math.toRadians(s-h),0, Math.toRadians(-n),0, 0,0, 0,0, 0,0, 0,0, 0,0, 0,0, 0,0, 0,0, 0,0);
    }

    public static void main(String[] args) throws Exception {
        var manager = DataContext.getDefault().getDataProvidersManager();
        manager.addProvider(new DirectoryCrawler(new File(args[0])));
        manager.addProvider(new DirectoryCrawler(new File("/inputs")));
        TimeScalesFactory.addUTCTAIOffsetsLoader(() -> List.of(new OffsetModel(new DateComponents(2017,1,1),37)));
        var ut1 = TimeScalesFactory.getUT1(IERS,true);
        var frame = FramesFactory.getITRF(IERS,true);
        var earth = new OneAxisEllipsoid(Constants.WGS84_EARTH_EQUATORIAL_RADIUS, Constants.WGS84_EARTH_FLATTENING,frame);
        var sun = fixed(137859926952.015,54228127881.435,23509422341.696);
        var moon = fixed(-179996231.920342,-312468450.131567,-169288918.592160);
        var stock = new TidalDisplacement(Constants.EIGEN5C_EARTH_EQUATORIAL_RADIUS,
            Constants.JPL_SSD_SUN_EARTH_PLUS_MOON_MASS_RATIO,Constants.JPL_SSD_EARTH_MOON_MASS_RATIO,sun,moon,IERS,false);
        var original = new TidalDisplacement(6378136.6,332946.0482/1.0123000371,1/0.0123000371,sun,moon,IERS,false);
        var field = TidalDisplacement.class.getDeclaredField("frequencyCorrectionDiurnal");
        var loader = IERSConventions.class.getDeclaredMethod("getTidalDisplacementFrequencyCorrectionDiurnal",
            String.class,int.class,int.class,int.class,int.class,int.class);
        field.setAccessible(true);
        loader.setAccessible(true);
        field.set(original,loader.invoke(null,"/dehant.txt",18,15,16,17,18));
        var plate = new TectonicsDisplacement(AbsoluteDate.J2000_EPOCH,new Vector3D(0.012,-0.021,0.003).scalarMultiply(1/Constants.JULIAN_YEAR));
        var blq = new OceanLoadingCoefficientsBLQFactory("^hardisp\\.blq$");
        var arguments = IERS.getNutationArguments(ut1);
        try (PrintWriter out = new PrintWriter(args[1])) {
            out.println("station,tt_s,ut1_s,x,y,z,stock_x,stock_y,stock_z,dehant_x,dehant_y,dehant_z,ocean_x,ocean_y,ocean_z,plate_x,plate_y,plate_z");
            for (String name : List.of("ONSALA","REYKJAVIK")) {
                var ocean = new OceanLoading(earth,blq.getCoefficients(name));
                for (int i=0; i<6; i++) {
                    var date = new AbsoluteDate(2024,4,12,i*4,17,30,ut1);
                    var ref = arguments.evaluateAll(date);
                    var site = new GeodeticPoint(Math.toRadians(i*27-67),Math.toRadians(i*59-150),100*i);
                    var position = earth.transform(site);
                    out.print(name+","+date.durationFrom(AbsoluteDate.J2000_EPOCH)+","+date.offsetFrom(
                        new AbsoluteDate(2000,1,1,12,0,0,ut1),ut1));
                    for (var vector : List.of(position,stock.displacement(ref,frame,position),
                        original.displacement(step2(ref,i*4+17.5/60),frame,position),
                        ocean.displacement(ref,frame,position),plate.displacement(ref,frame,position))) {
                        for (double x : vector.toArray()) out.print(","+x);
                    }
                    out.println();
                }
            }
        }
    }
}
