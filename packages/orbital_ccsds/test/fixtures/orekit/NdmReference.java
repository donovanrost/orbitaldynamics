import java.nio.file.Path;
import java.util.stream.Collectors;
import org.orekit.data.*;
import org.orekit.files.ccsds.ndm.ParserBuilder;

/** Read each complete exchange and report constituent classes in wire order. */
public class NdmReference {
    public static void main(String[] args) {
        DataContext.getDefault().getDataProvidersManager()
            .addProvider(new DirectoryCrawler(Path.of("data").toFile()));
        for (String file : args) {
            var source = new DataSource(Path.of(file).toFile());
            var doc = new ParserBuilder().buildNdmParser().parseMessage(source);
            System.out.println(file + " " + doc.getConstituents().stream()
                .map(m -> m.getClass().getSimpleName()).collect(Collectors.joining(" ")));
        }
    }
}
