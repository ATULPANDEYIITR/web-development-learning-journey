/* Day 120: Production Engineering & Mastery. Dependency-free Java 17 readiness assessment.
 * Compile: javac day_120_production_engineering_and_mastery.java
 * Run: java Day120ProductionEngineeringAndMastery
 */
import java.util.*;
class Day120ProductionEngineeringAndMastery{
 private record Control(String code,String name,int weight,boolean passed,String evidence,String remediation){}
 private record Metric(String name,double numerator,double denominator,String unit){}
 private record Result(double score,double ratio,int earned,int total,int passed,String status){}
 private static final List<Control> controls=List.of(
new Control("M01","Architecture and dependencies are documented",4,true,"The system diagram and important design decisions are available.","Record component owners, data flows and critical dependencies."),
new Control("M02","Security review covers application and infrastructure",5,true,"Authentication, authorization, secrets, dependencies and ingress are reviewed.","Track findings with severity, owner and remediation evidence."),
new Control("M03","Performance and capacity targets are verified",5,true,"Representative load and user-experience tests have results.","Retain test configuration, workload profile and measured limits."),
new Control("M04","Backups have been restored in a test exercise",5,false,"Backups exist, but a full restore has not been measured.","Restore into an isolated environment and record recovery time and data loss."),
new Control("M05","Incident runbooks and alert ownership are clear",4,true,"Critical alerts have a named owner and response steps.","Practice one incident scenario and update the runbook."),
new Control("M06","Release and portfolio evidence is reproducible",4,false,"The project is documented, but a clean-clone release walkthrough is incomplete.","Provide setup commands, test evidence, architecture notes and a clean deployment walkthrough.")
 );
 private static final Metric metric=new Metric("Production readiness controls verified",10,12,"controls");
 private static void validate(List<Control> a,Metric m){
  if(a==null||a.isEmpty())throw new IllegalArgumentException("At least one control is required");
  Set<String> seen=new HashSet<>();
  for(Control x:a){if(x.code()==null||x.code().isBlank()||!seen.add(x.code()))throw new IllegalArgumentException("Duplicate control code");if(x.weight()<=0)throw new IllegalArgumentException("Weight must be positive");}
  if(!Double.isFinite(m.numerator())||m.numerator()<0||!Double.isFinite(m.denominator())||m.denominator()<=0)throw new IllegalArgumentException("Invalid metric");
 }
 private static Result assess(List<Control> a,Metric m){
  validate(a,m);int total=0,earned=0,passed=0;
  for(Control x:a){total+=x.weight();if(x.passed()){earned+=x.weight();passed++;}}
  double score=100.0*earned/total;
  String status=score>=90?"READY FOR REVIEW":score>=75?"CONDITIONAL: REMEDIATE OPEN CONTROLS":"BLOCKED: HIGH-PRIORITY WORK REQUIRED";
  return new Result(score,100.0*m.numerator()/m.denominator(),earned,total,passed,status);
 }
 private static void report(Result r){
  System.out.println("DAY 120: PRODUCTION ENGINEERING & MASTERY | READINESS REPORT");
  System.out.printf(Locale.ROOT,"Weighted score : %.2f%%%n",r.score());
  System.out.println("Status         : "+r.status());
  System.out.println("Controls       : "+r.passed()+"/"+controls.size()+" passed");
  System.out.println("Weight earned  : "+r.earned()+"/"+r.total()+"\n\nCONTROL EVIDENCE");
  for(Control x:controls){System.out.println("["+(x.passed()?"PASS":"GAP ")+"] "+x.code()+" | "+x.name());System.out.println("       Evidence: "+x.evidence());if(!x.passed())System.out.println("       Action  : "+x.remediation());}
  System.out.println("\nDOMAIN METRIC");
  System.out.println(metric.name()+": "+metric.numerator()+"/"+metric.denominator()+" "+metric.unit());
  System.out.printf(Locale.ROOT,"Ratio: %.2f%%%n",r.ratio());
  System.out.println("This score summarizes example evidence; it is not certification.");
 }
 public static void main(String[] args){try{report(assess(controls,metric));}catch(RuntimeException e){System.err.println("Assessment failed: "+e.getMessage());System.exit(1);}}
}
