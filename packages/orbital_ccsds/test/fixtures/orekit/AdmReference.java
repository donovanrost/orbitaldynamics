import java.nio.file.*;
import java.util.*;
import org.orekit.data.*;
import org.orekit.errors.OrekitException;
import org.orekit.files.ccsds.ndm.ParserBuilder;
import org.orekit.files.ccsds.ndm.adm.apm.*;
import org.orekit.utils.TimeStampedAngularCoordinates;

/** Read every sample and each accessible logical block independently of writer round trips. */
public class AdmReference {
    static String attitude(ApmData d, ApmQuaternion q, Euler e, SpinStabilized s) {
        var single = new ApmData(null, d.getEpoch(), q, e, null, s, null);
        return AdmExchange.basis(single.getAttitude(null, null).getOrientation());
    }

    static String apm(ApmData d) {
        var blocks = new StringJoiner(",", "{", "}");
        var q = d.getQuaternionBlock();
        var e = d.getEulerBlock();
        var a = d.getAngularVelocityBlock();
        var s = d.getSpinStabilizedBlock();
        var i = d.getInertiaBlock();
        if (q != null) blocks.add("\"QUAT\":" + attitude(d, q, null, null));
        if (e != null) {
            if (e.hasAngles()) blocks.add("\"EULER\":" + attitude(d, null, e, null));
            if (e.hasRates()) blocks.add("\"euler_rates_rad_s\":" + Arrays.toString(e.getRotationRates()));
        }
        if (a != null) blocks.add("\"ANGVEL\":" + Arrays.toString(new double[]{
            Math.toDegrees(a.getAngVelX()), Math.toDegrees(a.getAngVelY()), Math.toDegrees(a.getAngVelZ())}));
        if (s != null) blocks.add("\"SPIN\":" + attitude(d, null, null, s));
        if (i != null) blocks.add("\"INERTIA\":" + Arrays.deepToString(i.getInertiaMatrix().getData()));
        var maneuvers = new StringJoiner(",", "[", "]");
        for (var m : d.getManeuvers()) maneuvers.add(Arrays.toString(m.getTorque().toArray()));
        blocks.add("\"MAN\":" + maneuvers);
        return blocks.toString();
    }

    static String reference(Path p) throws Exception {
        var source = new DataSource(p.toFile());
        var parser = new ParserBuilder();
        if (p.getFileName().toString().equals("v1-apm7.kvn")) parser = parser.withMissionReferenceDate(new org.orekit.time.AbsoluteDate("2008-03-12T06:54:37", org.orekit.time.TimeScalesFactory.getUTC()));
        var bytes = Files.readString(p);
        if (p.getFileName().toString().equals("g12.xml")) {
            return "{\"members\":" + parser.buildNdmParser().parseMessage(source).getConstituents().size() + "}";
        }
        if (bytes.contains("CCSDS_APM_VERS")) return apm(parser.buildApmParser().parseMessage(source).getData());
        var segments = new StringJoiner(",", "[", "]");
        for (var seg : parser.buildAemParser().parseMessage(source).getSegments()) {
            var rows = new StringJoiner(",", "[", "]");
            for (TimeStampedAngularCoordinates row : seg.getAngularCoordinates()) rows.add(AdmExchange.basis(row));
            segments.add(rows.toString());
        }
        return segments.toString();
    }

    public static void main(String[] args) throws Exception {
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(Path.of("data").toFile()));
        var refs = new StringJoiner(",\n", "{\n", "\n}\n");
        for (String file : Arrays.copyOfRange(args, 1, args.length)) {
            var path = Path.of(file);
            String value;
            try {
                value = reference(path);
            } catch (OrekitException ex) {
                value = "{\"parser_error\":\"" + ex.getSpecifier().toString() + "\"}";
            }
            refs.add("\"" + path.getFileName() + "\":" + value);
        }
        Files.writeString(Path.of(args[0]), refs.toString());
    }
}
