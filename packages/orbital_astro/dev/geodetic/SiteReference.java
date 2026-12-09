import java.util.Locale;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.orekit.bodies.GeodeticPoint;
import org.orekit.bodies.OneAxisEllipsoid;
import org.orekit.frames.Frame;
import org.orekit.frames.FramesFactory;
import org.orekit.frames.TopocentricFrame;
import org.orekit.time.AbsoluteDate;
import org.orekit.utils.Constants;

/** All vectors share a single Cartesian frame. No Earth rotation or time data is needed. */
public class SiteReference {
    static final Frame FRAME = FramesFactory.getGCRF();
    static final AbsoluteDate DATE = AbsoluteDate.J2000_EPOCH;
    static final OneAxisEllipsoid EARTH = new OneAxisEllipsoid(
        Constants.WGS84_EARTH_EQUATORIAL_RADIUS, Constants.WGS84_EARTH_FLATTENING, FRAME);

    // A circular meridian pass, radius in metres and angular speed in radians/s.
    static Vector3D position(double lat, double lon, double t) {
        double a = Math.toRadians(lat) + 0.001 * t;
        double l = Math.toRadians(lon);
        return new Vector3D(6978000 * Math.cos(a) * Math.cos(l),
                            6978000 * Math.cos(a) * Math.sin(l), 6978000 * Math.sin(a));
    }

    public static void main(String[] args) {
        Locale.setDefault(Locale.ROOT);
        System.out.println("lat,lon,height_km,t,mask_deg,x_km,y_km,z_km,az_deg,el_deg");
        for (double lat : new double[]{78, -70, 89.9, 0}) {
            double lon = lat < 0 ? -179.7 : 73.25;
            double height = lat > 80 ? -0.15 : 0.25;
            TopocentricFrame site = new TopocentricFrame(EARTH,
                new GeodeticPoint(Math.toRadians(lat), Math.toRadians(lon), height * 1000), "site");
            for (double mask : new double[]{0, 5}) {
                for (int sign : new int[]{-1, 1}) {
                    double low = 0, high = 1000;
                    for (int i = 0; i < 60; i++) {
                        double mid = (low + high) / 2;
                        double el = site.getElevation(position(lat, lon, sign * mid), FRAME, DATE);
                        if (Math.toDegrees(el) > mask) low = mid; else high = mid;
                    }
                    double t = sign * (low + high) / 2;
                    emit(site,lat,lon,height,t,mask,position(lat,lon,t));
                }
            }
            for (double t : new double[]{-500,-120,30,430}) {
                emit(site,lat,lon,height,t,-1,position(lat,lon + 3.25,t));
            }
        }
    }

    static void emit(TopocentricFrame site, double lat, double lon, double h, double t,
                     double mask, Vector3D pos) {
        System.out.printf("%.17g,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g,%.17g%n",
            lat,lon,h,t,mask,pos.getX()/1000,pos.getY()/1000,pos.getZ()/1000,
            Math.toDegrees(site.getAzimuth(pos,FRAME,DATE)),Math.toDegrees(site.getElevation(pos,FRAME,DATE)));
    }
}
