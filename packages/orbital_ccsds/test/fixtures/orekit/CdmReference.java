import java.nio.file.Path;
import java.util.Arrays;
import java.util.StringJoiner;
import org.hipparchus.linear.RealMatrix;
import org.orekit.data.*;
import org.orekit.files.ccsds.ndm.ParserBuilder;
import org.orekit.files.ccsds.ndm.cdm.CdmData;
import org.orekit.time.TimeScalesFactory;

/** Independent SI reference for CDM conjunction geometry and all supplied covariance entries. */
public class CdmReference {
    static String lower(RealMatrix matrix) {
        StringJoiner values = new StringJoiner(",", "[", "]");
        for (int i = 0; i < matrix.getRowDimension(); i++) {
            for (int j = 0; j <= i; j++) {
                double entry = matrix.getEntry(i, j);
                if (Double.isFinite(entry)) values.add(Double.toString(entry));
            }
        }
        return values.toString();
    }

    static String object(CdmData data) {
        var state = data.getStateVectorBlock();
        String alternate = "null";
        if (data.getXYZCovarianceBlock() != null)
            alternate = lower(data.getXYZCovarianceBlock().getXYZCovarianceMatrix());
        if (data.getSig3EigVec3CovarianceBlock() != null)
            alternate = Arrays.toString(data.getSig3EigVec3CovarianceBlock().getCsig3eigvec3());
        return "{\"position_m\":" + Arrays.toString(state.getPositionVector().toArray()) +
               ",\"velocity_m_s\":" + Arrays.toString(state.getVelocityVector().toArray()) +
               ",\"rtn\":" + lower(data.getRTNCovarianceBlock().getRTNCovarianceMatrix()) +
               ",\"alternate\":" + alternate + "}";
    }

    public static void main(String[] args) {
        DataContext.getDefault().getDataProvidersManager()
            .addProvider(new DirectoryCrawler(Path.of("data").toFile()));
        var message = new ParserBuilder().buildCdmParser().parseMessage(new DataSource(Path.of(args[0]).toFile()));
        var relative = message.getRelativeMetadata();
        System.out.println("{\"tca\":\"" + relative.getTca().toString(TimeScalesFactory.getUTC()) +
            "\",\"miss_m\":" + relative.getMissDistance() + ",\"objects\":[" +
            object(message.getDataObject1()) + "," + object(message.getDataObject2()) + "]}");
    }
}
