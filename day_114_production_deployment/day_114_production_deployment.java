/* Day 114: Production Deployment. Dependency-free Java 17 readiness assessment.
 * Compile: javac day_114_production_deployment.java
 * Run: java Day114ProductionDeployment
 */
import java.util.*;
class Day114ProductionDeployment{
    private record Control(String code,String name,int weight,boolean passed,String evidence,String remediation){}
    private record Metric(String name,double numerator,double denominator,String unit){}
    private record Result(double score,double ratio,int earned,int total,int passed,String status){}
    private static final List<Control> controls=List.of(
        new Control("R01","The production artifact is the tested build",5,true,"The promoted artifact is created once and identified by its source commit.","Promote the same immutable artifact through staging and production."),
        new Control("R02","Environment configuration is external to the image",5,true,"Environment-specific values are injected at deployment time.","Keep secrets outside images, repositories and build logs."),
        new Control("R03","Readiness checks pass before traffic is shifted",5,true,"The new version passes health and dependency checks.","Check application readiness, database access and critical dependencies."),
        new Control("R04","Traffic rollout has measurable stop conditions",5,false,"The canary rollout has no explicit error-rate or latency threshold.","Define thresholds and automatically pause or roll back when they are exceeded."),
        new Control("R05","Database migrations support safe deployment order",4,true,"The schema change is designed for backward-compatible rollout.","Use expand-and-contract migrations and verify rollback limitations."),
        new Control("R06","Rollback procedure is tested",5,false,"The previous application artifact is available but rollback has not been rehearsed.","Run a rollback exercise and document data migration recovery steps.")
    );
    private static final Metric metric=new Metric("Healthy canary requests",998,1000,"requests");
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
        System.out.println("DAY 114: PRODUCTION DEPLOYMENT | READINESS REPORT");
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
