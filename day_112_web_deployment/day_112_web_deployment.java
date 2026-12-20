/* Day 112: Web Deployment. Dependency-free Java 17 readiness assessment.
 * Compile: javac day_112_web_deployment.java
 * Run: java Day112WebDeployment
 */
import java.util.*;
class Day112WebDeployment{
    private record Control(String code,String name,int weight,boolean passed,String evidence,String remediation){}
    private record Metric(String name,double numerator,double denominator,String unit){}
    private record Result(double score,double ratio,int earned,int total,int passed,String status){}
    private static final List<Control> controls=List.of(
        new Control("W01","Domain records point to the intended endpoint",5,true,"The A/AAAA or CNAME records match the current deployment target.","Verify authoritative DNS answers and document record ownership."),
        new Control("W02","HTTPS certificates are valid and renewed",5,true,"The certificate chain and hostname are verified.","Automate issuance and renewal and alert on expiry."),
        new Control("W03","HTTP redirects to HTTPS",4,true,"Plain HTTP requests are redirected without exposing application data.","Use a permanent redirect after verifying the HTTPS endpoint."),
        new Control("W04","The reverse proxy hides private upstream ports",5,true,"Only the proxy is public; the app listens on a private interface.","Bind application ports privately and restrict firewall ingress."),
        new Control("W05","Proxy limits and forwarding headers are configured",4,false,"Request-size limits and trusted forwarding-header rules need review.","Set body-size and timeout limits and trust forwarded headers only from known proxies."),
        new Control("W06","Deployment smoke tests verify user-visible routes",4,true,"The homepage and health endpoint are checked after release.","Run an external HTTPS smoke test and verify expected status and headers.")
    );
    private static final Metric metric=new Metric("Deployment smoke checks passed",5,6,"checks");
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
        System.out.println("DAY 112: WEB DEPLOYMENT | READINESS REPORT");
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
