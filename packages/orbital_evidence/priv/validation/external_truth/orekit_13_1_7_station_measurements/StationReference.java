import java.io.*;
import java.util.*;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.orekit.bodies.*;
import org.orekit.data.*;
import org.orekit.estimation.measurements.*;
import org.orekit.estimation.measurements.modifiers.RangeTroposphericDelayModifier;
import org.orekit.frames.*;
import org.orekit.models.earth.ITURP834AtmosphericRefraction;
import org.orekit.models.earth.troposphere.*;
import org.orekit.orbits.CartesianOrbit;
import org.orekit.propagation.SpacecraftState;
import org.orekit.time.*;
import org.orekit.utils.*;

/** Values and local Jacobians in SI. Numeric columns after the station metadata
 * are the receive PV, predicted component and six derivatives in receive PV. */
public class StationReference {
  static final ObservableSatellite SAT = new ObservableSatellite(0);
  static final double[] ZERO = {0,0}, ONE = {1,1};
  static final Frame ECI = FramesFactory.getEME2000();
  static final double MU = 3.986004418e14;
  static GroundStation station;
  static double lat, lon, height;
  static PrintWriter out;
  static Range range(AbsoluteDate d, boolean two) { return new Range(station,two,d,0,1,1,SAT); }
  static double distance(SpacecraftState s, double dt, boolean two) {
    SpacecraftState shifted=s.shiftedBy(dt);
    return range(shifted.getDate(),two).estimateWithoutDerivatives(new SpacecraftState[]{shifted}).getEstimatedValue()[0];
  }
  static void row(String name, SpacecraftState s,double val,double[] h) {
    out.printf("%s,%.8f,%.8f,%.8f",name,lat,lon,height);
    for (double x:s.getPosition().toArray()) out.print(","+x);
    for (double x:s.getVelocity().toArray()) out.print(","+x);
    out.print(","+val);
    for (double x:h) out.print(","+x);
    out.println();
  }
  static void measurement(String name, ObservedMeasurement<?> obs, SpacecraftState s) {
    var estimated=obs.estimate(0,0,new SpacecraftState[]{s});
    double[] y=estimated.getEstimatedValue();
    double[][] h=estimated.getStateDerivatives(0);
    for(int i=0;i<y.length;i++) row(name+i,s,y[i],h[i]);
  }
  public static void main(String[] args) throws Exception {
    Locale.setDefault(Locale.ROOT);
    DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(new File(args[0])));
    TimeScalesFactory.addUTCTAIOffsetsLoader(()->List.of(new OffsetModel(new DateComponents(2017,1,1),37)));
    AbsoluteDate d=new AbsoluteDate("2024-04-12T12:00:00",TimeScalesFactory.getUTC());
    Frame fixed=FramesFactory.getITRF(IERSConventions.IERS_2010,true);
    OneAxisEllipsoid earth=new OneAxisEllipsoid(Constants.WGS84_EARTH_EQUATORIAL_RADIUS, Constants.WGS84_EARTH_FLATTENING,fixed);
    try(PrintWriter writer=new PrintWriter(args[1])) {
      out=writer;
      out.println("model,lat_deg,lon_deg,height_m,x_m,y_m,z_m,vx_m_s,vy_m_s,vz_m_s,value,hx,hy,hz,hvx,hvy,hvz");
      for(double[] cfg:new double[][]{{32,-118,300,12,1200000},{-55,24,1000,63,37000000},{17,41,40,37,850000}}) {
        lat=cfg[0]; lon=cfg[1]; height=cfg[2];
        GeodeticPoint site=new GeodeticPoint(Math.toRadians(lat),Math.toRadians(lon),height);
        TopocentricFrame topo=new TopocentricFrame(earth,site,"station");
        station=new GroundStation(topo);
        for(var driver: List.of(station.getPrimeMeridianOffsetDriver(),station.getPolarOffsetXDriver(),station.getPolarOffsetYDriver(),station.getClockOffsetDriver())) driver.setReferenceDate(d);
        double az=1.1, el=Math.toRadians(cfg[3]);
        Vector3D ray=new Vector3D(Math.sin(az)*Math.cos(el),Math.cos(az)*Math.cos(el),Math.sin(el));
        Transform tr=topo.getTransformTo(ECI,d);
        Vector3D p=tr.transformPosition(ray.scalarMultiply(cfg[4]));
        Vector3D v=tr.transformVector(new Vector3D(0.75,0.6,-0.1).normalize()).scalarMultiply(cfg[4]>1e7?3070:7550);
        SpacecraftState s=new SpacecraftState(new CartesianOrbit(new PVCoordinates(p,v),ECI,d,MU));
        row("startPV",s.shiftedBy(-2),0,new double[6]);        measurement("azel",new AngularAzEl(station,d,ZERO,ONE,ONE,SAT),s);
        measurement("radec",new AngularRaDec(station,ECI,d,ZERO,ONE,ONE,SAT),s);
        for(boolean two:new boolean[]{false,true}) {
          String suffix=two?"2":"1";
          Range m=range(d,two);
          measurement("range"+suffix,m,s);
          measurement("orekitRate"+suffix,new RangeRate(station,d,0,1,1,two,SAT),s);
          row("rate"+suffix,s,(8*(distance(s,0.5,two)-distance(s,-0.5,two))-(distance(s,1,two)-distance(s,-1,two)))/6,new double[6]);
          row("integrated"+suffix,s,(distance(s,0,two)-distance(s,-2,two))/2,new double[6]);
          var participants=m.estimateWithoutDerivatives(new SpacecraftState[]{s}).getParticipants();
          var bounce=participants[participants.length-2];
          NiellMappingFunctionModel niell=new NiellMappingFunctionModel();
          double legSum=0;
          for(int i=0;i<participants.length;i++) if(i!=participants.length-2) {
            var event=participants[i];
            var look=topo.getTrackingCoordinates(bounce.getPosition(),ECI,event.getDate());
            double[] factors=niell.mappingFactors(look,site,d);
            legSum+=2.3*factors[0]+0.12*factors[1];
          }
          row("delay"+suffix,s,legSum/(two?2:1),new double[6]);
          var tagLook=topo.getTrackingCoordinates(s.getPosition(),ECI,d);
          double[] maps=niell.mappingFactors(tagLook,site,d);
          var modifier=new RangeTroposphericDelayModifier(new ConstantTroposphericModel(new TroposphericDelay(2.3,0.12,2.3*maps[0],0.12*maps[1])));
          m.addModifier(modifier);
          row("modifier"+suffix,s,m.estimateWithoutDerivatives(new SpacecraftState[]{s}).getEstimatedValue()[0]-distance(s,0,two),new double[6]);
        }
        double measuredEl=new AngularAzEl(station,d,ZERO,ONE,ONE,SAT).estimateWithoutDerivatives(new SpacecraftState[]{s}).getEstimatedValue()[1];
        row("apparent",s,measuredEl+new ITURP834AtmosphericRefraction(height).getRefraction(measuredEl),new double[6]);
        for(double day:new double[]{0,80,180}) {
          double[] maps=new NiellMappingFunctionModel().mappingFactors(new TrackingCoordinates(az,el,cfg[4]),site,d.shiftedBy(day*86400));
          row("hydro"+(int)day,s,maps[0],new double[6]);
          row("wet"+(int)day,s,maps[1],new double[6]);
        }
      }
    }
  }
}
