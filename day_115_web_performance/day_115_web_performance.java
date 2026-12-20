/* Day 115: Web Performance. Dependency-free Java 17 readiness assessment.
 * Compile: javac day_115_web_performance.java
 * Run: java Day115WebPerformance
 */
import java.util.*;
class Day115WebPerformance{
 private record Control(String code,String name,int weight,boolean passed,String evidence,String remediation){}
 private record Metric(String name,double numerator,double denominator,String unit){}
 private record Result(double score,double ratio,int earned,int total,int passed,String status){}
 private static final List<Control> controls=List.of(
new Control("V01","Largest Contentful Paint is within its target",5,true,"The representative page loads its main content within the selected budget.","Optimize the critical rendering path, server response and hero image."),
new Control("V02","Interaction to Next Paint is measured",5,false,"Interaction responsiveness has not yet been validated with representative field data.","Reduce long tasks, split expensive work and measure real interactions."),
new Control("V03","Cumulative Layout Shift is controlled",5,true,"Images and embedded areas reserve their dimensions before loading.","Set width and height or aspect-ratio for visual media."),
new Control("V04","Images and static assets are optimized",4,true,"Images use responsive sizes and suitable modern formats.","Generate appropriately sized AVIF/WebP assets and lazy-load off-screen media."),
new Control("V05","JavaScript is split and unused code is removed",4,true,"Route-level chunks reduce the initial bundle.","Analyze bundles and defer non-critical code."),
new Control("V06","Caching and performance budgets are monitored",4,false,"Cache policy is defined but not checked in continuous integration.","Set cache headers and enforce size and Web Vitals budgets in CI.")
 );
 private static final Metric metric=new Metric("Largest Contentful Paint / performance budget",2.1,2.5,"seconds");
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
  System.out.println("DAY 115: WEB PERFORMANCE | READINESS REPORT");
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
