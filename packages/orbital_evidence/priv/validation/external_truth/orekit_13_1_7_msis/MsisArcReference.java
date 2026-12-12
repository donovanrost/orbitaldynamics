import java.io.*;
import java.nio.file.*;
import java.util.*;
import org.hipparchus.CalculusFieldElement;
import org.hipparchus.analysis.differentiation.Gradient;
import org.hipparchus.analysis.differentiation.GradientField;
import org.hipparchus.geometry.euclidean.threed.*;
import org.hipparchus.ode.events.Action;
import org.hipparchus.ode.nonstiff.DormandPrince853Integrator;
import org.orekit.bodies.OneAxisEllipsoid;
import org.orekit.data.DataSource;
import org.orekit.forces.drag.*;
import org.orekit.forces.gravity.J2OnlyPerturbation;
import org.orekit.frames.*;
import org.orekit.models.earth.atmosphere.*;
import org.orekit.models.earth.atmosphere.data.*;
import org.orekit.orbits.*;
import org.orekit.propagation.*;
import org.orekit.propagation.numerical.*;
import org.orekit.propagation.events.*;
import org.orekit.time.*;
import org.orekit.utils.*;

class MsisArcReference {
    static final double MU=398600.4418e9, R=6378136.3;
    static final Frame INERTIAL=FramesFactory.getEME2000();
    static void check(double a,double b) {
        if(a!=b) throw new AssertionError("CSV / Orekit mismatch: "+a+" vs "+b);
    }
    static CssiSpaceWeatherData weather(Path dir) throws Exception {
        var input=dir.resolve("weather.txt").toFile();
        var loader=new CssiSpaceWeatherDataLoader(TimeScalesFactory.getUTC());
        try(var in=new FileInputStream(input)){loader.loadData(in,input.getName());}
        var raw=loader.getDataSet().iterator();
        for(var line:Files.readAllLines(dir.resolve("audit.csv"))){
            var fields=line.split(",");
            var r=raw.next();
            if(!r.getDate().getComponents(TimeScalesFactory.getUTC()).getDate().toString().equals(fields[0]))throw new AssertionError(fields[0]);
            check(r.getF107Obs(),Double.parseDouble(fields[1]));
            check(r.getCtr81Obs(),Double.parseDouble(fields[2]));
            check(r.getApAvg(),Double.parseDouble(fields[3]));
            for(int i=0;i<8;i++)check(r.getThreeHourlyAp(i),Double.parseDouble(fields[i+4]));
        }
        if(raw.hasNext())throw new AssertionError("extra weather row");
        return new CssiSpaceWeatherData(new DataSource(input));
    }
    static ExtendedPositionProvider sun(Path path,AbsoluteDate start)throws Exception{
        var rows=new ArrayList<Vector3D>();
        for(String line:Files.readAllLines(path)){
            var v=line.split(",");
            rows.add(new Vector3D(Double.parseDouble(v[1])*1000,Double.parseDouble(v[2])*1000,Double.parseDouble(v[3])*1000));
        }
        return new ExtendedPositionProvider(){
            public <T extends CalculusFieldElement<T>> FieldVector3D<T> getPosition(FieldAbsoluteDate<T> date,Frame frame){
                var x=date.durationFrom(start).divide(120).add(1);
                int i=(int)Math.floor(x.getReal());
                var pos=new FieldVector3D<>(x.subtract(i).negate().add(1),rows.get(i),x.subtract(i),rows.get(i+1));
                return INERTIAL.getStaticTransformTo(frame,date).transformPosition(pos);
            }
        };
    }
    static void run(Path dir,String date,double height)throws Exception{
        var utc=TimeScalesFactory.getUTC();
        var start=new AbsoluteDate(date+"T00:00:00",utc);
        var fixed=FramesFactory.getITRF(IERSConventions.IERS_2010,true);
        var earth=new OneAxisEllipsoid(6378137.,1./298.257223563,fixed);
        var cssi=weather(dir);
        // A trial stage at the right endpoint still belongs to the previous
        // segment. CSSI inputs are constant throughout each observed UTC slot.
        AbsoluteDate[] slot={start};
        var drivers=new NRLMSISE00InputParameters(){
            public AbsoluteDate getMinDate(){return cssi.getMinDate();}
            public AbsoluteDate getMaxDate(){return cssi.getMaxDate();}
            public double getDailyFlux(AbsoluteDate t){return cssi.getDailyFlux(slot[0]);}
            public double getAverageFlux(AbsoluteDate t){return cssi.getAverageFlux(slot[0]);}
            public double[] getAp(AbsoluteDate t){return cssi.getAp(slot[0]);}
        };
        var model=new NRLMSISE00(drivers,sun(dir.resolve("sun.csv"),start),earth,utc).withSwitch(9,-1);
        Atmosphere atmosphere=new Atmosphere(){
            public Frame getFrame(){return fixed;}
            public double getDensity(AbsoluteDate t,Vector3D r,Frame f){
                return model.getDensity(t,f.getStaticTransformTo(fixed,t).transformPosition(r),fixed);
            }
            public <T extends CalculusFieldElement<T>> T getDensity(FieldAbsoluteDate<T> t,FieldVector3D<T> r,Frame f){
                return model.getDensity(t,f.getStaticTransformTo(fixed,t).transformPosition(r),fixed);
            }
        };
        double radius=R+height*1000,speed=Math.sqrt(MU/radius);
        var orbit=new CartesianOrbit(new PVCoordinates(new Vector3D(radius,0,0),new Vector3D(0,speed*.6,speed*.8)),INERTIAL,start,MU);
        // Differentiate the actual Orekit force in Cartesian SI coordinates.
        var field = GradientField.getField(6);
        var point = orbit.getPosition().toArray();
        var velocity = orbit.getPVCoordinates().getVelocity().toArray();
        var fr = new FieldVector3D<>(Gradient.variable(6,0,point[0]),Gradient.variable(6,1,point[1]),Gradient.variable(6,2,point[2]));
        var fv = new FieldVector3D<>(Gradient.variable(6,3,velocity[0]),Gradient.variable(6,4,velocity[1]),Gradient.variable(6,5,velocity[2]));
        var ft = new FieldAbsoluteDate<>(field,start);
        var fo = new FieldCartesianOrbit<>(new FieldPVCoordinates<>(fr,fv), INERTIAL,ft,Gradient.constant(6,MU));
        var fs = new FieldSpacecraftState<>(fo).withMass(Gradient.constant(6,250.));
        var dragForce = new DragForce(atmosphere,new IsotropicDrag(1.,2.2),false);
        var acceleration = dragForce.acceleration(fs,dragForce.getParameters(field,ft));
        var air = atmosphere.getVelocity(start,orbit.getPosition(),INERTIAL);
        try (var local = new PrintWriter(dir.resolve("partials.csv").toFile())) {
            local.print(date);
            for(double x:air.toArray())local.print(","+x/1000.);
            for(Gradient a:acceleration.toArray())
                for(double x:a.getGradient())local.print(","+x);
            local.println();
        }
        try(var out=new PrintWriter(dir.resolve("arc.csv").toFile())){
            for(boolean drag:new boolean[]{false,true}){
                var solver=new NumericalPropagator(new DormandPrince853Integrator(1e-7,20.,1e-7,2e-14));
                solver.setOrbitType(OrbitType.CARTESIAN);
                solver.setInitialState(new SpacecraftState(orbit).withMass(250.));
                solver.addForceModel(new J2OnlyPerturbation(MU,R,1.08262668e-3,INERTIAL));
                if(drag)solver.addForceModel(new DragForce(atmosphere,new IsotropicDrag(1.,2.2),false));
                var mats=solver.setupMatricesComputation("stm",null,null);
                var epochs=new AbsoluteDate[23];
                for(int k=0;k<23;k++)epochs[k]=start.shiftedBy((k+1)*10800.);
                solver.addEventDetector(new DateDetector(epochs).withHandler((s,d,inc)->Action.RESET_DERIVATIVES));
                for(int n=1;n<=3;n++){
                    SpacecraftState st=null;
                    for(int k=0;k<8;k++){
                        int slotNumber=(n-1)*8+k;
                        slot[0]=start.shiftedBy((slotNumber+.5)*10800);
                        st=solver.propagate(start.shiftedBy((slotNumber+1)*10800.));
                    }
                    out.print((drag?"drag":"vacuum")+","+n);
                    for(double a:st.getPosition().toArray())out.print(","+a/1000);
                    for(double a:st.getPVCoordinates().getVelocity().toArray())out.print(","+a/1000);
                    var phi=mats.getStateTransitionMatrix(st);
                    for(int i=0;i<6;i++)for(int j=0;j<6;j++)out.print(","+phi.getEntry(i,j));
                    out.println();
                }
            }
        }
    }
    public static void main(String[] args)throws Exception{
        TimeScalesFactory.addUTCTAIOffsetsLoader(()->List.of(new OffsetModel(new DateComponents(2017,1,1),37)));
        if (args.length == 1) {
            Path dir = Path.of(args[0]);
            var cssi = weather(dir);
            var utc = TimeScalesFactory.getUTC();
            try (var out = new PrintWriter(dir.resolve("lookup.csv").toFile())) {
                for (String day : new String[]{"2020-01-25","2020-01-26","2020-01-30","2020-01-31","2020-02-01","2020-02-02","2020-02-13"}) {
                    var midnight = new AbsoluteDate(day + "T00:00:00", utc);
                    for (int offset : new int[]{-1,0,1,10799,10800,10801,43199,43200,43201}) {
                        var t = midnight.shiftedBy(offset);
                        out.print(day + "," + offset + "," + cssi.getDailyFlux(t) + "," + cssi.getAverageFlux(t));
                        for (double ap : cssi.getAp(t)) out.print("," + ap);
                        out.println();
                    }
                }
            }
        } else {
            run(Path.of(args[0]),args[1],Double.parseDouble(args[2]));
        }
    }
}
