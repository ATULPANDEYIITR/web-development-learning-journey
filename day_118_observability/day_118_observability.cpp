/* Day 118: Observability. Dependency-free C++17 readiness assessment.
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_118_observability.cpp -o readiness_lab
 * Run: ./readiness_lab
 */
#include <iomanip>
#include <iostream>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
struct Control{std::string code,name;int weight;bool passed;std::string evidence,remediation;};
struct Metric{std::string name;double numerator,denominator;std::string unit;};
const std::vector<Control> controls={
{"O01","Application logs are structured and useful",4,true,"Logs include timestamp, severity, service and correlation identifiers.","Use structured JSON and avoid secrets or unnecessary personal data."},
{"O02","Service metrics cover traffic, errors and latency",5,true,"Request rate, error rate and latency distributions are measured.","Use histograms for latency and bounded-cardinality labels."},
{"O03","Traces connect cross-service requests",5,true,"Trace context is propagated across service boundaries.","Instrument inbound and outbound operations using OpenTelemetry."},
{"O04","SLIs and SLOs reflect user-facing reliability",5,false,"Availability is measured but no agreed error budget exists.","Define an SLI, target window and error-budget policy."},
{"O05","Alerts are actionable and tied to user impact",4,true,"Alerts identify service, symptom and runbook.","Alert on sustained symptoms rather than noisy single samples."},
{"O06","Telemetry retention and privacy are governed",4,false,"Retention and sensitive-field filters need formal review.","Set retention, access controls and redaction before collecting production data."},
};
const Metric metric{"Telemetry signal families implemented",3,3,"signals"};
struct Result{double score,ratio;int earned,total,passed;};
void validate(const std::vector<Control>& a,const Metric& m){
 if(a.empty())throw std::invalid_argument("At least one control is required");
 std::set<std::string> seen;
 for(const auto& x:a){if(x.code.empty()||!seen.insert(x.code).second)throw std::invalid_argument("Duplicate control code");if(x.weight<=0)throw std::invalid_argument("Weight must be positive");}
 if(m.numerator<0||m.denominator<=0)throw std::invalid_argument("Invalid metric");
}
Result assess(const std::vector<Control>& a,const Metric& m){
 validate(a,m);int total=0,earned=0,passed=0;
 for(const auto& x:a){total+=x.weight;if(x.passed){earned+=x.weight;++passed;}}
 return {100.0*earned/total,100.0*m.numerator/m.denominator,earned,total,passed};
}
std::string statusFor(double s){if(s>=90)return "READY FOR REVIEW";if(s>=75)return "CONDITIONAL: REMEDIATE OPEN CONTROLS";return "BLOCKED: HIGH-PRIORITY WORK REQUIRED";}
int main(){
 try{
  const auto r=assess(controls,metric);
  std::cout<<std::fixed<<std::setprecision(2);
  std::cout<<"DAY 118: OBSERVABILITY | READINESS REPORT\n";
  std::cout<<"Weighted score : "<<r.score<<"%\nStatus         : "<<statusFor(r.score)<<"\n";
  std::cout<<"Controls       : "<<r.passed<<"/"<<controls.size()<<" passed\n";
  std::cout<<"Weight earned  : "<<r.earned<<"/"<<r.total<<"\n\nCONTROL EVIDENCE\n";
  for(const auto& x:controls){std::cout<<"["<<(x.passed?"PASS":"GAP ")<<"] "<<x.code<<" | "<<x.name<<"\n";std::cout<<"       Evidence: "<<x.evidence<<"\n";if(!x.passed)std::cout<<"       Action  : "<<x.remediation<<"\n";}
  std::cout<<"\nDOMAIN METRIC\n"<<metric.name<<": "<<metric.numerator<<"/"<<metric.denominator<<" "<<metric.unit<<"\nRatio: "<<r.ratio<<"%\n";
  std::cout<<"This score summarizes example evidence; it is not certification.\n";return 0;
 }catch(const std::exception& e){std::cerr<<"Assessment failed: "<<e.what()<<"\n";return 1;}
}
