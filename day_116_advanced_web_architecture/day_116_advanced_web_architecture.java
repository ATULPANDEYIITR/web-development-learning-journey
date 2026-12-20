/* Day 116: Advanced Web Architecture. Dependency-free Java 17 readiness assessment.
 * Compile: javac day_116_advanced_web_architecture.java
 * Run: java Day116AdvancedWebArchitecture
 */
import java.util.*;
class Day116AdvancedWebArchitecture{
 private record Control(String code,String name,int weight,boolean passed,String evidence,String remediation){}
 private record Metric(String name,double numerator,double denominator,String unit){}
 private record Result(double score,double ratio,int earned,int total,int passed,String status){}
 private static final List<Control> controls=List.of(
new Control("A01","Business capabilities map to clear modules",5,true,"Core domains have named responsibilities and ownership.","Define bounded contexts around business capabilities, not database tables."),
new Control("A02","Dependencies point through stable interfaces",5,true,"Modules do not import each other's private implementation details.","Use public contracts and dependency inversion."),
new Control("A03","Data ownership is explicit",5,false,"Two modules still update the same business tables.","Assign authoritative ownership and publish changes through APIs or events."),
new Control("A04","Cross-module communication is observable",4,true,"Important calls and events carry correlation identifiers.","Propagate trace context and record contract-level failures."),
new Control("A05","Architecture decisions record trade-offs",4,true,"Key decisions describe context, alternatives and consequences.","Maintain short Architecture Decision Records with owners and review dates."),
new Control("A06","Service boundaries match operational capacity",5,false,"The current team and platform are not yet ready to operate many independent services.","Start with a modular monolith unless independent scaling or ownership justifies extraction.")
 );
 private static final Metric metric=new Metric("Documented architecture decisions",6,8,"decisions");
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
  System.out.println("DAY 116: ADVANCED WEB ARCHITECTURE | READINESS REPORT");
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
