/* Day 118: Observability. Dependency-free Java 17 readiness assessment.
 * Compile: javac day_118_observability.java
 * Run: java Day118Observability
 */
import java.util.*;
class Day118Observability{
 private record Control(String code,String name,int weight,boolean passed,String evidence,String remediation){}
 private record Metric(String name,double numerator,double denominator,String unit){}
 private record Result(double score,double ratio,int earned,int total,int passed,String status){}
 private static final List<Control> controls=List.of(
new Control("O01","Application logs are structured and useful",4,true,"Logs include timestamp, severity, service and correlation identifiers.","Use structured JSON and avoid secrets or unnecessary personal data."),
new Control("O02","Service metrics cover traffic, errors and latency",5,true,"Request rate, error rate and latency distributions are measured.","Use histograms for latency and bounded-cardinality labels."),
new Control("O03","Traces connect cross-service requests",5,true,"Trace context is propagated across service boundaries.","Instrument inbound and outbound operations using OpenTelemetry."),
new Control("O04","SLIs and SLOs reflect user-facing reliability",5,false,"Availability is measured but no agreed error budget exists.","Define an SLI, target window and error-budget policy."),
new Control("O05","Alerts are actionable and tied to user impact",4,true,"Alerts identify service, symptom and runbook.","Alert on sustained symptoms rather than noisy single samples."),
new Control("O06","Telemetry retention and privacy are governed",4,false,"Retention and sensitive-field filters need formal review.","Set retention, access controls and redaction before collecting production data.")
 );
 private static final Metric metric=new Metric("Telemetry signal families implemented",3,3,"signals");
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
  System.out.println("DAY 118: OBSERVABILITY | READINESS REPORT");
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
