import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.StringJoiner;
import org.orekit.data.*;
import org.orekit.files.ccsds.ndm.*;
import org.orekit.files.ccsds.ndm.adm.acm.*;
import org.orekit.files.ccsds.utils.generation.*;

/** Compare raw A-to-B action before any attitude-provider endpoint reversal. */
public class AcmExchange {
    static String truth(AcmData data) {
        var states = new StringJoiner(",", "[", "]");
        for (var history : data.getAttitudeBlocks()) {
            var sample = history.getAttitudeStates().getFirst();
            if (sample.getRateElementsType() == RateElementsType.GYRO_BIAS) {
                states.add(Arrays.toString(sample.getElements()));
            } else {
                states.add(AdmExchange.basis(history.getAngularCoordinates().getFirst()));
            }
        }
        var cov = new StringJoiner(",", "[", "]");
        for (var history : data.getCovarianceBlocks()) {
            var matrix = history.getCovariances().getFirst().getMatrix();
            var diag = new double[matrix.getRowDimension()];
            for (int i = 0; i < diag.length; ++i) diag[i] = matrix.getEntry(i, i);
            cov.add(Arrays.toString(diag));
        }
        var p = data.getPhysicBlock();
        var m = data.getManeuverBlocks();
        var q = m.get(1).getTargetAttitude();
        var ad = data.getAttitudeDeterminationBlock();
        var sensor = ad.getSensorsUsed().getFirst();
        return "{\"states\":" + states + ",\"covariances\":" + cov +
            ",\"masses\":[" + p.getWetMass() + "," + p.getDryMass() + "]" +
            ",\"cp\":" + Arrays.toString(p.getCenterOfPressure().toArray()) +
            ",\"times\":[" + m.get(0).getBeginTime() + "," + m.get(0).getDuration() + "," +
            m.get(1).getBeginTime() + "," + m.get(1).getEndTime() + "," +
            m.get(2).getBeginTime() + "," + m.get(2).getDuration() + "]" +
            ",\"momentum\":" + Arrays.toString(m.get(0).getTargetMomentum().toArray()) +
            ",\"target\":[" + q.getQ1() + "," + q.getQ2() + "," + q.getQ3() + "," + q.getQ0() + "]" +
            ",\"spin\":" + m.get(2).getTargetSpinRate() +
            ",\"method\":\"" + ad.getMethod().name() + "\",\"dimension\":" + ad.getNbStates() +
            ",\"sensor_count\":" + ad.getSensorsUsed().size() +
            ",\"frequency\":" + sensor.getSensorFrequency() +
            ",\"noise\":" + Arrays.toString(sensor.getSensorNoiseCovariance()) + "}";
    }

    public static void main(String[] args) throws Exception {
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(Path.of("data").toFile()));
        var common = new ParserBuilder().buildAcmParser().parseMessage(new DataSource(Path.of("common.xml").toFile()));
        if (common.getData().getAttitudeBlocks().size() != 6) throw new AssertionError("missing history");
        for (var fmt : new String[]{"kvn", "xml"}) {
            var acm = new ParserBuilder().buildAcmParser().parseMessage(new DataSource(Path.of("input." + fmt).toFile()));
            Files.writeString(Path.of(fmt + ".json"), truth(acm.getData()));
            var output = new StringBuilder();
            var name = "acm." + fmt;
            try (Generator gen = fmt.equals("xml") ? new XmlGenerator(output, 2, name, 0, false, null)
                                                   : new KvnGenerator(output, 20, name, 0, 0)) {
                new WriterBuilder().buildAcmWriter().writeMessage(gen, acm);
            }
            Files.writeString(Path.of(name), output);
        }
    }
}
