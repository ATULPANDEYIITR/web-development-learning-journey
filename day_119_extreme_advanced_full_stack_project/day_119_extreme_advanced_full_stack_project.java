/* Day 119: Extreme Advanced Full-Stack Project. Dependency-free Java 17 readiness assessment.
 * Compile: javac day_119_extreme_advanced_full_stack_project.java
 * Run: java Day119ExtremeAdvancedFullStackProject
 */
import java.util.*;
class Day119ExtremeAdvancedFullStackProject{
 private record Control(String code,String name,int weight,boolean passed,String evidence,String remediation){}
 private record Metric(String name,double numerator,double denominator,String unit){}
 private record Result(double score,double ratio,int earned,int total,int passed,String status){}
 private static final List<Control> controls=List.of(
new Control("X01","Tenant identity is enforced at every data boundary",5,true,"API queries are scoped to the authenticated tenant.","Derive tenant context from a verified identity and enforce it in repository queries."),
new Control("X02","Authentication and authorization are separate",5,true,"Authentication establishes identity and RBAC checks permissions.","Centralize policy checks and deny by default."),
new Control("X03","Critical writes use transactions and constraints",5,true,"Database constraints protect uniqueness and referential integrity.","Use transactions for multi-step writes and test concurrent requests."),
new Control("X04","Background work is idempotent and retry-safe",4,false,"The queue retries jobs but duplicate execution is not yet fully protected.","Use idempotency keys, bounded retries and dead-letter handling."),
new Control("X05","Realtime events do not bypass authorization",5,true,"Subscriptions verify tenant and resource access.","Authorize every subscription and avoid broadcasting private payloads."),
new Control("X06","The application has automated tests and deployment gates",5,false,"Core tests exist, but production deployment still lacks a complete release gate.","Add integration tests, migration checks, image scanning and deployment smoke tests.")
 );
 private static final Metric metric=new Metric("SaaS acceptance tests completed",18,24,"tests");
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
  System.out.println("DAY 119: EXTREME ADVANCED FULL-STACK PROJECT | READINESS REPORT");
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
