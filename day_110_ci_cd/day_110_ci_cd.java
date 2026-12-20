/* Day 110: CI/CD. Dependency-free Java 17 readiness assessment.
 * Compile: javac day_110_ci_cd.java
 * Run: java Day110CiCd
 */
import java.util.*;
class Day110CiCd{
    private record Control(String code,String name,int weight,boolean passed,String evidence,String remediation){}
    private record Metric(String name,double numerator,double denominator,String unit){}
    private record Result(double score,double ratio,int earned,int total,int passed,String status){}
    private static final List<Control> controls=List.of(
        new Control("P01","Pull requests trigger automated validation",5,true,"The workflow runs on pull requests and pushes to the primary branch.","Define explicit pull_request and push triggers."),
        new Control("P02","Formatting, linting and tests run before packaging",5,true,"Quality gates execute before the artifact is published.","Fail the pipeline when lint or tests fail."),
        new Control("P03","Build artifacts are immutable and traceable",4,true,"The artifact records the source commit and build identifier.","Attach commit SHA, version and checksum metadata."),
        new Control("P04","Workflow permissions follow least privilege",5,false,"The sample workflow still grants broader token access than the job needs.","Set contents: read by default and grant deploy permissions only to the deploy job."),
        new Control("P05","Deployment uses protected environments",5,true,"Production deployment is associated with an approval-controlled environment.","Configure environment reviewers and deployment branch restrictions."),
        new Control("P06","Failure and rollback paths are documented",4,false,"A failed deployment is detected, but rollback is still a manual undocumented step.","Add health verification and a tested rollback command or workflow.")
    );
    private static final Metric metric=new Metric("Successful required pipeline stages",4,6,"stages");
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
        System.out.println("DAY 110: CI/CD | READINESS REPORT");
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
