import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.orekit.bodies.OneAxisEllipsoid;
import org.orekit.frames.Frame;
import org.orekit.frames.FramesFactory;
import org.orekit.orbits.KeplerianOrbit;
import org.orekit.orbits.PositionAngleType;
import org.orekit.propagation.analytical.KeplerianPropagator;
import org.orekit.propagation.events.AngularSeparationDetector;
import org.orekit.propagation.events.EventsLogger;
import org.orekit.propagation.events.InterSatDirectViewDetector;
import org.orekit.propagation.events.handlers.ContinueOnEvent;
import org.orekit.time.AbsoluteDate;
import org.orekit.utils.AbsolutePVCoordinates;

public class CrosslinkReference {
    static final AbsoluteDate START = AbsoluteDate.J2000_EPOCH;
    static final Frame FRAME = FramesFactory.getGCRF();

    static KeplerianPropagator satellite(double inclination, double phase) {
        return new KeplerianPropagator(new KeplerianOrbit(
            7000000, 0, inclination, 0, 0, phase, PositionAngleType.TRUE,
            FRAME, START, 3.986004418e14));
    }

    static void report(EventsLogger log, String name) {
        for (var event : log.getLoggedEvents()) {
            System.out.println(name + " " + event.getDate().durationFrom(START));
        }
        log.clearLoggedEvents();
    }

    public static void main(String[] args) {
        var a = satellite(0, 0);
        var b = satellite(1.2, 0.2);
        var earth = new OneAxisEllipsoid(6378137, 1 / 298.257223563, FRAME);
        var los = new InterSatDirectViewDetector(earth, b)
            .withSkimmingAltitude(80000).withMaxCheck(10).withThreshold(1e-9)
            .withHandler(new ContinueOnEvent());
        var log = new EventsLogger();
        a.addEventDetector(log.monitorDetector(los));
        a.propagate(START.shiftedBy(86400));
        report(log, "los");
        a.clearEventsDetectors();

        var sun = new AbsolutePVCoordinates(FRAME, START, new Vector3D(1.5e11, 0, 0), Vector3D.ZERO);
        var sep = new AngularSeparationDetector(sun, a, 1.55)
            .withMaxCheck(10).withThreshold(1e-9).withHandler(new ContinueOnEvent());
        var target = satellite(1.2, 0.2);
        target.addEventDetector(log.monitorDetector(sep));
        target.propagate(START.shiftedBy(86400));
        report(log, "sun");
    }
}
