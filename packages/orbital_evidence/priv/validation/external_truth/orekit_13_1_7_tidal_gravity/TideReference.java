package org.orekit.forces.gravity;

import java.io.*;
import java.lang.reflect.Proxy;
import java.nio.file.*;
import java.util.*;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.orekit.bodies.CelestialBody;
import org.orekit.data.*;
import org.orekit.forces.gravity.potential.*;
import org.orekit.frames.*;
import org.orekit.time.*;
import org.orekit.utils.*;

/** Raw Orekit providers. No interpolation or orbit integration. */
public class TideReference {
    static final IERSConventions IERS = IERSConventions.IERS_2010;
    static final double R = 6378136.3, MU = 3.986004415e14;

    static CelestialBody body(String line, double gm) {
        double[] xyz = Arrays.stream(line.split(" ")).limit(3).mapToDouble(Double::parseDouble).toArray();
        Vector3D position = new Vector3D(xyz).scalarMultiply(1000);
        return (CelestialBody) Proxy.newProxyInstance(CelestialBody.class.getClassLoader(),
            new Class[]{CelestialBody.class}, (obj,method,args) -> switch (method.getName()) {
                case "getGM" -> gm;
                case "getPosition" -> position;
                default -> throw new UnsupportedOperationException(method.getName());
            });
    }

    public static void main(String[] args) throws Exception {
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(new File(args[0])));
        TimeScalesFactory.addUTCTAIOffsetsLoader(() -> List.of(
            new OffsetModel(new DateComponents(1999,1,1),32),
            new OffsetModel(new DateComponents(2006,1,1),33),
            new OffsetModel(new DateComponents(2009,1,1),34),
            new OffsetModel(new DateComponents(2012,7,1),35),
            new OffsetModel(new DateComponents(2015,7,1),36),
            new OffsetModel(new DateComponents(2017,1,1),37)));
        var ut1 = TimeScalesFactory.getUT1(IERS,true);
        var eop = ut1.getEOPHistory();
        var frame = FramesFactory.getITRF(IERS,true);
        var lines = Files.readAllLines(Path.of("/inputs/bodies.txt"));
        var sun = body(lines.get(0),1.32712440018e20);
        var moon = body(lines.get(1),4.902800066e12);
        var love = IERS.getLoveNumbers();
        var step2 = IERS.getTideFrequencyDependenceFunction(ut1);
        var zero = (TimeVectorFunction) Proxy.newProxyInstance(TimeVectorFunction.class.getClassLoader(),
            new Class[]{TimeVectorFunction.class}, (obj,m,a) -> new double[5]);
        var reader = new FESCnmSnmReader("synthetic.dat",1e-11);
        reader.setMaxParseDegree(3);
        reader.setMaxParseOrder(3);
        try (var stream = new FileInputStream("/case/synthetic.dat")) {
            reader.loadData(stream,"synthetic.dat");
        }
        var models = new LinkedHashMap<String,NormalizedSphericalHarmonicsProvider>();
        models.put("step1",new SolidTidesField(love,zero,0,null,frame,R,MU,TideSystem.TIDE_FREE,sun,moon));
        models.put("solid",new SolidTidesField(love,step2,0,null,frame,R,MU,TideSystem.TIDE_FREE,sun,moon));
        models.put("zero",new SolidTidesField(love,step2,IERS.getPermanentTide(),null,frame,R,MU,TideSystem.ZERO_TIDE,sun,moon));
        models.put("pole",new SolidTidesField(love,zero,0,IERS.getSolidPoleTide(eop),frame,R,MU,TideSystem.TIDE_FREE));
        models.put("ocean_pole",new SolidTidesField(love,zero,0,IERS.getOceanPoleTide(eop),frame,R,MU,TideSystem.TIDE_FREE));
        models.put("ocean",new OceanTidesField(R,MU,reader.getWaves(),IERS.getNutationArguments(ut1),null));
        var wobble = IERS.getClass().getDeclaredMethod("computePoleWobble",AbsoluteDate.class,EOPHistory.class);
        wobble.setAccessible(true);
        var gh = HolmesFeatherstoneAttractionModel.class.getDeclaredMethod("gradientHessian",AbsoluteDate.class,Vector3D.class,double.class);
        gh.setAccessible(true);
        try (var out = new PrintWriter(args[1])) {
            int i = 0;
            for (String iso : List.of("2003-05-06T03:10:00","2008-07-03T17:21:03","2024-04-12T07:00:00","2026-11-01T00:00:00")) {
                var date = new AbsoluteDate(iso,TimeScalesFactory.getUTC());
                double tt = date.durationFrom(AbsoluteDate.J2000_EPOCH);
                double u = tt + date.timeScalesOffset(ut1,TimeScalesFactory.getTT());
                double[] w = (double[]) wobble.invoke(IERS,date,eop);
                var pos = new Vector3D(6600000-900000*i,800000+1400000*i,-1550000+1700000*i++);
                for (var entry : models.entrySet()) {
                    var p = entry.getValue();
                    var harmonics = p.onDate(date);
                    var model = new HolmesFeatherstoneAttractionModel(frame,p);
                    var result = gh.invoke(model,date,pos,MU);
                    var method = result.getClass().getDeclaredMethod("getHessian");
                    method.setAccessible(true);
                    var h = (double[][]) method.invoke(result);
                    out.print(entry.getKey()+","+tt+","+u+","+w[0]/Constants.ARC_SECONDS_TO_RADIANS+","+w[1]/Constants.ARC_SECONDS_TO_RADIANS);
                    for (double x : pos.toArray()) out.print(","+x/1000);
                    for (double a : model.gradient(date,pos,MU)) out.print(","+a/1000);
                    for (int j=0;j<3;j++) for (int k=j;k<3;k++) out.print(","+h[k][j]);
                    for (int n=2;n<=p.getMaxDegree();n++) for (int m=0;m<=n;m++)
                        out.print(","+harmonics.getNormalizedCnm(n,m)+","+(m==0?0.0:harmonics.getNormalizedSnm(n,m)));
                    out.println();
                }
            }
        }
    }
}
