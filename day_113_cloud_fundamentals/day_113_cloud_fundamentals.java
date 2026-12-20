/* Day 113: Cloud Fundamentals. Dependency-free Java 17 readiness assessment.
 * Compile: javac day_113_cloud_fundamentals.java
 * Run: java Day113CloudFundamentals
 */
import java.util.*;
class Day113CloudFundamentals{
    private record Control(String code,String name,int weight,boolean passed,String evidence,String remediation){}
    private record Metric(String name,double numerator,double denominator,String unit){}
    private record Result(double score,double ratio,int earned,int total,int passed,String status){}
    private static final List<Control> controls=List.of(
        new Control("F01","Workloads are placed in an appropriate compute model",4,true,"The workload's runtime and scaling profile are documented.","Compare virtual machines, containers and serverless using workload requirements."),
        new Control("F02","Data storage matches access and durability needs",5,true,"Persistent records and static objects use suitable storage classes.","Separate transactional databases from object storage and define retention."),
        new Control("F03","Network boundaries and ingress are explicit",5,true,"Public ingress is limited to the load-balancer layer.","Place databases and internal services in private subnets."),
        new Control("F04","Availability design covers a failure domain",5,false,"The sample design depends on one availability zone.","Distribute critical workloads across independent zones and test failover."),
        new Control("F05","Identity and secret access follow least privilege",5,true,"Workloads use scoped identities rather than embedded long-lived keys.","Prefer short-lived workload identities and narrowly scoped policies."),
        new Control("F06","Monthly cost and budget alerts are defined",4,false,"Egress and managed-service charges are not included in the estimate.","Model compute, storage, requests, backup and data transfer, then configure alerts.")
    );
    private static final Metric metric=new Metric("Estimated monthly spend / budget",760,1000,"USD");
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
        System.out.println("DAY 113: CLOUD FUNDAMENTALS | READINESS REPORT");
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
