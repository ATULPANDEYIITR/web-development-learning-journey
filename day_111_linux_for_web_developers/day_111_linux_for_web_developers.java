/* Day 111: Linux for Web Developers. Dependency-free Java 17 readiness assessment.
 * Compile: javac day_111_linux_for_web_developers.java
 * Run: java Day111LinuxForWebDevelopers
 */
import java.util.*;
class Day111LinuxForWebDevelopers{
    private record Control(String code,String name,int weight,boolean passed,String evidence,String remediation){}
    private record Metric(String name,double numerator,double denominator,String unit){}
    private record Result(double score,double ratio,int earned,int total,int passed,String status){}
    private static final List<Control> controls=List.of(
        new Control("L01","Application files have a dedicated owner and group",4,true,"The service account owns only the files it needs.","Use a dedicated service user and avoid running applications as root."),
        new Control("L02","Sensitive files use restrictive permissions",5,true,"Environment and private key files are not readable by all users.","Apply least-privilege permissions such as 600 for private keys."),
        new Control("L03","The service is supervised and restarts safely",5,true,"The service manager tracks the application process.","Use systemd or an equivalent supervisor with restart limits."),
        new Control("L04","Remote access uses key-based authentication",5,false,"Password-based SSH access has not yet been disabled.","Install public keys, verify access, then disable password login where policy permits."),
        new Control("L05","Logs are retained and searchable",4,true,"Service logs include timestamps and can be queried by unit.","Use journald or centralized logging with a defined retention policy."),
        new Control("L06","Open ports and running processes are reviewed",4,true,"The host exposes only documented service ports.","Inspect listening sockets and disable unused services.")
    );
    private static final Metric metric=new Metric("Linux hardening controls passed",5,6,"controls");
    private static void validate(List<Control> a,Metric m){
        if(a==null||a.isEmpty())throw new IllegalArgumentException("At least one control is required");
        Set<String> seen=new HashSet<>();
        for(Control x:a){
            if(x.code()==null||x.code().isBlank()||!seen.add(x.code()))throw new IllegalArgumentException("Control codes must be unique");
            if(x.weight()<=0)throw new IllegalArgumentException("Weight must be positive");
        }
        if(!Double.isFinite(m.numerator())||m.numerator()<0||!Double.isFinite(m.denominator())||m.denominator()<=0)
            throw new IllegalArgumentException("Invalid metric");
    }
    private static String statusFor(double s){
        if(s>=90)return "READY FOR REVIEW";
        if(s>=75)return "CONDITIONAL: REMEDIATE OPEN CONTROLS";
        return "BLOCKED: HIGH-PRIORITY WORK REQUIRED";
    }
    private static Result assess(List<Control> a,Metric m){
        validate(a,m);int total=0,earned=0,passed=0;
        for(Control x:a){total+=x.weight();if(x.passed()){earned+=x.weight();passed++;}}
        double score=100.0*earned/total;
        return new Result(score,100.0*m.numerator()/m.denominator(),earned,total,passed,statusFor(score));
    }
    private static void report(Result r){
        System.out.println("DAY 111: LINUX FOR WEB DEVELOPERS | READINESS REPORT");
        System.out.printf(Locale.ROOT,"Weighted score : %.2f%%%n",r.score());
        System.out.println("Status         : "+r.status());
        System.out.println("Controls       : "+r.passed()+"/"+controls.size()+" passed");
        System.out.println("Weight earned  : "+r.earned()+"/"+r.total()+"\n\nCONTROL EVIDENCE");
        for(Control x:controls){
            System.out.println("["+(x.passed()?"PASS":"GAP ")+"] "+x.code()+" | "+x.name());
            System.out.println("       Evidence: "+x.evidence());
            if(!x.passed())System.out.println("       Action  : "+x.remediation());
        }
        System.out.println("\nDOMAIN METRIC");
        System.out.println(metric.name()+": "+metric.numerator()+"/"+metric.denominator()+" "+metric.unit());
        System.out.printf(Locale.ROOT,"Ratio: %.2f%%%n",r.ratio());
        System.out.println("This score summarizes sample evidence; it is not certification.");
    }
    public static void main(String[] args){
        try{report(assess(controls,metric));}
        catch(RuntimeException e){System.err.println("Assessment failed: "+e.getMessage());System.exit(1);}
    }
}
