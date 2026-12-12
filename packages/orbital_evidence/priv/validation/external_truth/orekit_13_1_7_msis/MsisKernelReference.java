import java.io.PrintWriter;
import java.lang.reflect.Constructor;
import java.lang.reflect.Method;
import java.util.Locale;
import org.orekit.models.earth.atmosphere.NRLMSISE00;
import org.orekit.time.TimeScalesFactory;

// Exercise the pinned model kernel with independent geodetic coordinates,
// local solar time and UT. Frame and clock conversions belong to the arc tests.
public final class MsisKernelReference {
    public static void main(String[] args) throws Exception {
        var base = new NRLMSISE00(null, null, null, TimeScalesFactory.getTAI());
        var inner = Class.forName(NRLMSISE00.class.getName() + "$Output");
        Constructor<?> constructor = inner.getDeclaredConstructors()[0];
        constructor.setAccessible(true);
        Method run = inner.getDeclaredMethod("gtd7d", double.class);
        Method density = inner.getDeclaredMethod("getDensity", int.class);
        run.setAccessible(true);
        density.setAccessible(true);
        int[] heights = {0,10,30,50,70,73,90,100,120,150,200,250,300,400,600,1000,1500,5000,36000};
        try (var out = new PrintWriter(args[0])) {
            out.println("day,ut_s,alt_km,latitude_deg,longitude_deg,lst_h,f107a,f107,ap,storm,density_kg_m3");
            for (int regime = 0; regime < 4; regime++) {
                for (int i = 0; i < heights.length; i++) {
                    int day = 1 + (i*37 + regime*19) % 365;
                    int sec = (i*12347) % 86400;
                    int lat = -90 + ((i + regime) % 7)*30;
                    int lon = -180 + ((3*i+regime)%9)*45;
                    int lst = (5*i+regime)%24;
                    int fa = new int[]{65,150,240,300}[regime];
                    int f = fa + i%13;
                    int ap = new int[]{0,4,25,400}[regime];
                    boolean storm = regime >= 2;
                    double[] history = {ap,ap,ap/2.0,ap/4.0,ap/8.0,ap/16.0,ap/32.0};
                    var model = storm ? base.withSwitch(9,-1) : base;
                    var state = constructor.newInstance(model, day, sec, lat, lon, lst, fa, f, history);
                    run.invoke(state, heights[i]);
                    out.printf(Locale.ROOT,"%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%.17g%n",
                            day,sec,heights[i],lat,lon,lst,fa,f,ap,storm?1:0,density.invoke(state,5));
                }
            }
        }
    }
}
