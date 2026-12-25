import java.nio.file.*;
import java.util.List;
import org.orekit.data.DataSource;
import org.orekit.files.ccsds.ndm.*;
import org.orekit.files.ccsds.utils.generation.*;
import org.orekit.time.*;

/** Convert through Orekit's independent ODM object model and report selected SI values. */
public class Exchange {
    public static void main(String[] args) throws Exception {
        org.orekit.data.DataContext.getDefault().getDataProvidersManager()
                .addProvider(new org.orekit.data.DirectoryCrawler(Path.of("data").toFile()));
        String type = args[0];
        DataSource input = new DataSource(Path.of(args[1]).toFile());
        ParserBuilder parser = new ParserBuilder().withMu(3.986004418e14);
        WriterBuilder writer = new WriterBuilder();
        StringBuilder text = new StringBuilder();
        String target = args[2];
        String summary;
        try (Generator gen = target.endsWith(".xml") ?
                new XmlGenerator(text, 2, target, type.equals("ocm") ? 86400 : 0, false, null) :
                new KvnGenerator(text, 20, target, type.equals("ocm") ? 86400 : 0, 0)) {
            switch (type) {
                case "opm" -> {
                    var message = parser.buildOpmParser().parseMessage(input);
                    writer.buildOpmWriter().writeMessage(gen, message);
                    summary = "{\"x_m\":" + message.getPVCoordinates().getPosition().getX() +
                            ",\"maneuvers\":" + message.getNbManeuvers() + "}";
                }
                case "omm" -> {
                    var message = parser.buildOmmParser().parseMessage(input);
                    writer.buildOmmWriter().writeMessage(gen, message);
                    summary = "{\"eccentricity\":" + message.getData().getKeplerianElementsBlock().getE() +
                            ",\"inclination_rad\":" + message.getData().getKeplerianElementsBlock().getI() + "}";
                }
                case "oem" -> {
                    var message = parser.buildOemParser().parseMessage(input);
                    writer.buildOemWriter().writeMessage(gen, message);
                    var first = message.getSegments().getFirst();
                    summary = "{\"segments\":" + message.getSegments().size() +
                            ",\"first_segment_samples\":" + first.getCoordinates().size() +
                            ",\"first_x_m\":" + first.getCoordinates().getFirst().getPosition().getX() + "}";
                }
                case "ocm" -> {
                    var message = parser.buildOcmParser().parseMessage(input);
                    writer.buildOcmWriter().writeMessage(gen, message);
                    var data = message.getData();
                    var trajectories = data.getTrajectoryBlocks();
                    var maneuvers = data.getManeuverBlocks();
                    summary = "{\"x_m\":" + trajectories.getFirst().getTrajectoryStates().getFirst().getElements()[0] +
                            ",\"a_m\":" + trajectories.get(1).getTrajectoryStates().getFirst().getElements()[0] +
                            ",\"xz_m2\":" + data.getCovarianceBlocks().getFirst().getCovariances().getFirst().getMatrix().getEntry(0, 2) +
                            ",\"thrust_n\":" + maneuvers.getFirst().getManeuvers().getFirst().getThrust().getY() +
                            ",\"release_m_s\":" + maneuvers.get(1).getManeuvers().getFirst().getDeployDv().getX() + "}";
                }
                case "tdm" -> {
                    var converter = new org.orekit.files.ccsds.ndm.tdm.IdentityConverter();
                    var message = parser.withRangeUnitsConverter(converter).buildTdmParser().parseMessage(input);
                    writer.withRangeUnitsConverter(converter).buildTdmWriter().writeMessage(gen, message);
                    var segments = new java.util.StringJoiner(",", "[", "]");
                    for (var segment : message.getSegments()) {
                        var observations = new java.util.StringJoiner(",", "[", "]");
                        for (var row : segment.getData().getObservations()) {
                            observations.add("[\"" + row.getType() + "\",\"" +
                                    row.getEpoch().toString(TimeScalesFactory.getUTC()) + "\"," +
                                    row.getMeasurement() + "]");
                        }
                        segments.add("{\"mode\":\"" + segment.getMetadata().getMode() +
                                "\",\"observations\":" + observations + "}");
                    }
                    summary = "{\"segments\":" + segments + "}";
                }
                default -> throw new IllegalArgumentException(type);
            }
        }
        Files.writeString(Path.of(target), text.toString());
        Files.writeString(Path.of(args[3]), summary + "\n");
    }
}
