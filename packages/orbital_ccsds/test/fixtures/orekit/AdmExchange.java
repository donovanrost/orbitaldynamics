import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.StringJoiner;
import org.hipparchus.geometry.euclidean.threed.Vector3D;
import org.orekit.data.*;
import org.orekit.files.ccsds.ndm.*;
import org.orekit.files.ccsds.utils.generation.*;
import org.orekit.frames.FramesFactory;
import org.orekit.utils.TimeStampedAngularCoordinates;

/** Independent external-to-body coordinate action and body-frame spin at the first sample. */
public class AdmExchange {
    static String basis(TimeStampedAngularCoordinates sample) {
        var vectors = new StringJoiner(",", "[", "]");
        for (var axis : new Vector3D[]{Vector3D.PLUS_I, Vector3D.PLUS_J, Vector3D.PLUS_K}) {
            vectors.add(Arrays.toString(sample.getRotation().applyTo(axis).toArray()));
        }
        return "{\"basis\":" + vectors + ",\"omega_deg_s\":" +
                Arrays.toString(sample.getRotationRate().scalarMultiply(180 / Math.PI).toArray()) + "}";
    }

    public static void main(String[] args) throws Exception {
        DataContext.getDefault().getDataProvidersManager().addProvider(new DirectoryCrawler(Path.of("data").toFile()));
        String family = args[0], target = args[2];
        DataSource source = new DataSource(Path.of(args[1]).toFile());
        var parser = new ParserBuilder();
        var writer = new WriterBuilder();
        var output = new StringBuilder();
        String truth;
        try (Generator gen = target.endsWith(".xml") ? new XmlGenerator(output, 2, target, 0, false, null)
                                                     : new KvnGenerator(output, 20, target, 0, 0)) {
            if (family.equals("apm")) {
                var apm = parser.buildApmParser().parseMessage(source);
                truth = basis(apm.getAttitude(FramesFactory.getEME2000(), null).getOrientation());
                writer.buildApmWriter().writeMessage(gen, apm);
            } else {
                var aem = parser.buildAemParser().parseMessage(source);
                var seg = aem.getSegments().getFirst();
                var sample = seg.getAngularCoordinates().getFirst();
                var provider = seg.getAttitudeProvider().getAttitude(null, sample.getDate(), FramesFactory.getEME2000());
                truth = "{\"sample\":" + basis(sample) + ",\"provider\":" + basis(provider.getOrientation()) + "}";
                writer.buildAemWriter().writeMessage(gen, aem);
            }
        }
        Files.writeString(Path.of(target), output);
        Files.writeString(Path.of(args[3]), truth + "\n");
    }
}
