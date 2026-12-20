/* Day 117: Scalability Engineering. Dependency-free C++17 readiness assessment.
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_117_scalability_engineering.cpp -o readiness_lab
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
{"S01","Application instances are stateless",5,true,"User session state is not tied to a single process.","Move shared session state to a suitable external store."},
{"S02","Load balancing excludes unhealthy instances",5,true,"Health checks remove instances that cannot serve traffic.","Use readiness checks and connection draining."},
{"S03","Database connections are bounded",5,true,"The connection pool has an explicit maximum.","Calculate total connections across all replicas and leave administrative headroom."},
{"S04","Cache policy defines freshness and invalidation",4,false,"Hot reads are cached, but invalidation behavior is not fully defined.","Set TTLs, event-driven invalidation and a strategy for hot keys."},
{"S05","Queues apply back-pressure and bounded retries",5,true,"Workers retry transient failures with limits and dead-letter handling.","Use exponential backoff, idempotency keys and queue-depth alerts."},
{"S06","Capacity is tested above expected peak",4,false,"Load testing has not yet covered the forecast peak plus safety margin.","Run realistic load tests and document the saturation point."},
};
const Metric metric{"Tested request demand served",8500,10000,"requests/second"};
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
  std::cout<<"DAY 117: SCALABILITY ENGINEERING | READINESS REPORT\n";
  std::cout<<"Weighted score : "<<r.score<<"%\nStatus         : "<<statusFor(r.score)<<"\n";
  std::cout<<"Controls       : "<<r.passed<<"/"<<controls.size()<<" passed\n";
  std::cout<<"Weight earned  : "<<r.earned<<"/"<<r.total<<"\n\nCONTROL EVIDENCE\n";
  for(const auto& x:controls){std::cout<<"["<<(x.passed?"PASS":"GAP ")<<"] "<<x.code<<" | "<<x.name<<"\n";std::cout<<"       Evidence: "<<x.evidence<<"\n";if(!x.passed)std::cout<<"       Action  : "<<x.remediation<<"\n";}
  std::cout<<"\nDOMAIN METRIC\n"<<metric.name<<": "<<metric.numerator<<"/"<<metric.denominator<<" "<<metric.unit<<"\nRatio: "<<r.ratio<<"%\n";
  std::cout<<"This score summarizes example evidence; it is not certification.\n";return 0;
 }catch(const std::exception& e){std::cerr<<"Assessment failed: "<<e.what()<<"\n";return 1;}
}
