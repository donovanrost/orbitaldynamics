import java.io.*;
import java.util.*;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.orekit.bodies.*;
import org.orekit.data.*;
import org.orekit.estimation.measurements.*;
import org.orekit.frames.*;
import org.orekit.models.earth.ionosphere.*;
import org.orekit.orbits.CartesianOrbit;
import org.orekit.propagation.SpacecraftState;
import org.orekit.time.*;
import org.orekit.utils.*;

/** All lengths in metres. Epochs are offsets from the first tag. */
public class TrackingReference {
  static final Frame FRAME = FramesFactory.getEME2000();
  static final ObservableSatellite SAT = new ObservableSatellite(0);
  static final double C = Constants.SPEED_OF_LIGHT;
  static GroundStation rx, tx;
  static AbsoluteDate start;
  static GroundStation site(OneAxisEllipsoid earth, double lat, double lon, String id) {
    var topo = new TopocentricFrame(earth, new GeodeticPoint(Math.toRadians(lat),Math.toRadians(lon),300),id);
    var site = new GroundStation(topo);
    for (var driver : List.of(site.getPrimeMeridianOffsetDriver(),site.getPolarOffsetXDriver(),
                               site.getPolarOffsetYDriver(),site.getClockOffsetDriver()))
      driver.setReferenceDate(start);
    return site;
  }
  record Path(double up, double down) {
    double duration() { return up+down; }
  }
  static Path path(SpacecraftState s, int n, boolean forward) {
    var d = s.getDate();
    if (!forward) {
      ObservedMeasurement<?> m = n == 3 ? new BistaticRange(tx,rx,d,0,1,1,SAT)
                                         : new Range(rx,n==2,d,0,1,1,SAT);
      var est = m.estimateWithoutDerivatives(new SpacecraftState[]{s});
      var events = est.getParticipants();
      double down = d.durationFrom(events[events.length-2].getDate());
      double total = est.getEstimatedValue()[0]*(n==2 ? 2 : 1)/C;
      return new Path(total-down,down);
    }
    var ground = (n==3 ? tx : rx).getBaseFrame();
    PVCoordinatesProvider satellite = (epoch,frame) -> s.shiftedBy(epoch.durationFrom(d)).getPVCoordinates(frame);
    double up = n==1 ? 0 : AbstractMeasurement.signalTimeOfFlightAdjustableReceiver(
        ground.getPosition(d,FRAME),d,satellite,d,FRAME);
    double down = AbstractMeasurement.signalTimeOfFlightAdjustableReceiver(s.shiftedBy(up).getPosition(),
        d.shiftedBy(up),rx.getBaseFrame(),d.shiftedBy(up),FRAME);
    return new Path(up,down);
  }
  static SpacecraftState perturb(SpacecraftState s,int i,double h) {
    var delta = List.of(Vector3D.PLUS_I,Vector3D.PLUS_J,Vector3D.PLUS_K).get(i%3).scalarMultiply(h);
    return state(s.getPosition().add(i<3 ? delta : Vector3D.ZERO),
                 s.getVelocity().add(i>=3 ? delta : Vector3D.ZERO),s.getDate());
  }
  static SpacecraftState state(Vector3D p,Vector3D v,AbsoluteDate t) {
    return new SpacecraftState(new CartesianOrbit(new PVCoordinates(p,v),FRAME,t,3.986004418e14));
  }
  static void print(PrintWriter out, double... values) {
    for (double x: values) out.print(","+x);
  }
  public static void main(String[] args) throws Exception {
    DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(new File(args[0])));
    TimeScalesFactory.addUTCTAIOffsetsLoader(()->List.of(new OffsetModel(new DateComponents(2017,1,1),37)));
    start = new AbsoluteDate("2024-04-12T12:00:00",TimeScalesFactory.getUTC());
    var earth = new OneAxisEllipsoid(Constants.WGS84_EARTH_EQUATORIAL_RADIUS,
        Constants.WGS84_EARTH_FLATTENING,FramesFactory.getITRF(IERSConventions.IERS_2010,true));
    rx=site(earth,32,-118,"rx");
    tx=site(earth,35,-113,"tx");
    var tr=rx.getBaseFrame().getTransformTo(FRAME,start);
    var s0=state(tr.transformPosition(new Vector3D(220000,240000,780000)),
                 tr.transformVector(new Vector3D(7200,1500,-300)),start);
    try(var out=new PrintWriter(args[1])) {
      var mapping=new SingleLayerModelMappingFunction(450000);
      var model=new EstimatedIonosphericModel(mapping,50);
      for(double e:new double[]{0.1,0.5,1.4}) {
        out.print("iono");
        print(out,e,mapping.mappingFactor(e),model.pathDelay(e,2.1e9,new double[]{50}));
        out.println();
      }
      for(int n=1;n<=3;n++) for(boolean forward:new boolean[]{false,true}) {
        double m=n==1 ? 1 : 880.0/749;
        for(double t:new double[]{0,60}) {
          var s=s0.shiftedBy(t);
          Path p=path(s,n,forward);
          out.print("path");
          print(out,n,forward?1:0,t,p.up,p.down,C*p.duration());
          print(out,s.getPosition().toArray());
          print(out,s.getVelocity().toArray());
          for(int i=0;i<6;i++) {
            double h=i<3 ? 150 : 100;
            print(out,C*(path(perturb(s,i,h),n,forward).duration()-
                         path(perturb(s,i,-h),n,forward).duration())/(2*h));
          }
          out.println();
        }
        double a=path(s0,n,forward).duration(), b=path(s0.shiftedBy(60),n,forward).duration();
        double rate=0;
        int[] weights={1,-8,0,8,-1};
        for(int i=-2;i<=2;i++) rate+=weights[i+2]*path(s0.shiftedBy(i*0.25),n,forward).duration()/3;
        for(double slope:new double[]{0,0.4,1000}) {
          double x=forward ? 0 : -a, y=forward ? 60 : 60-b;
          double dt=forward ? 60+b-a : 60;
          double f=7.2e9+slope*x, g=7.2e9+slope*y;
          double mean=m*(f+g)*0.5*(y-x)/dt;
          out.print("carrier");
          print(out,n,forward?1:0,slope,m*f*(forward ? 1/(1+rate) : 1-rate),mean,
                (forward ? mean : m*f)/(C*dt),-(forward ? mean : m*g)/(C*dt));
          out.println();
        }
      }
    }
  }
}
