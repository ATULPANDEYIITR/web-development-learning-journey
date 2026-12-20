/* Day 117: Scalability Engineering. Dependency-free Java 17 readiness assessment.
 * Compile: javac day_117_scalability_engineering.java
 * Run: java Day117ScalabilityEngineering
 */
import java.util.*;
class Day117ScalabilityEngineering{
 private record Control(String code,String name,int weight,boolean passed,String evidence,String remediation){}
 private record Metric(String name,double numerator,double denominator,String unit){}
 private record Result(double score,double ratio,int earned,int total,int passed,String status){}
 private static final List<Control> controls=List.of(
new Control("S01","Application instances are stateless",5,true,"User session state is not tied to a single process.","Move shared session state to a suitable external store."),
new Control("S02","Load balancing excludes unhealthy instances",5,true,"Health checks remove instances that cannot serve traffic.","Use readiness checks and connection draining."),
new Control("S03","Database connections are bounded",5,true,"The connection pool has an explicit maximum.","Calculate total connections across all replicas and leave administrative headroom."),
new Control("S04","Cache policy defines freshness and invalidation",4,false,"Hot reads are cached, but invalidation behavior is not fully defined.","Set TTLs, event-driven invalidation and a strategy for hot keys."),
new Control("S05","Queues apply back-pressure and bounded retries",5,true,"Workers retry transient failures with limits and dead-letter handling.","Use exponential backoff, idempotency keys and queue-depth alerts."),
new Control("S06","Capacity is tested above expected peak",4,false,"Load testing has not yet covered the forecast peak plus safety margin.","Run realistic load tests and document the saturation point.")
 );
 private static final Metric metric=new Metric("Tested request demand served",8500,10000,"requests/second");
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
  System.out.println("DAY 117: SCALABILITY ENGINEERING | READINESS REPORT");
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
