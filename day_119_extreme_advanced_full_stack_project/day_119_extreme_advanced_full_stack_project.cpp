/* Day 119: Extreme Advanced Full-Stack Project. Dependency-free C++17 readiness assessment.
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_119_extreme_advanced_full_stack_project.cpp -o readiness_lab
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
{"X01","Tenant identity is enforced at every data boundary",5,true,"API queries are scoped to the authenticated tenant.","Derive tenant context from a verified identity and enforce it in repository queries."},
{"X02","Authentication and authorization are separate",5,true,"Authentication establishes identity and RBAC checks permissions.","Centralize policy checks and deny by default."},
{"X03","Critical writes use transactions and constraints",5,true,"Database constraints protect uniqueness and referential integrity.","Use transactions for multi-step writes and test concurrent requests."},
{"X04","Background work is idempotent and retry-safe",4,false,"The queue retries jobs but duplicate execution is not yet fully protected.","Use idempotency keys, bounded retries and dead-letter handling."},
{"X05","Realtime events do not bypass authorization",5,true,"Subscriptions verify tenant and resource access.","Authorize every subscription and avoid broadcasting private payloads."},
{"X06","The application has automated tests and deployment gates",5,false,"Core tests exist, but production deployment still lacks a complete release gate.","Add integration tests, migration checks, image scanning and deployment smoke tests."},
};
const Metric metric{"SaaS acceptance tests completed",18,24,"tests"};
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
  std::cout<<"DAY 119: EXTREME ADVANCED FULL-STACK PROJECT | READINESS REPORT\n";
  std::cout<<"Weighted score : "<<r.score<<"%\nStatus         : "<<statusFor(r.score)<<"\n";
  std::cout<<"Controls       : "<<r.passed<<"/"<<controls.size()<<" passed\n";
  std::cout<<"Weight earned  : "<<r.earned<<"/"<<r.total<<"\n\nCONTROL EVIDENCE\n";
  for(const auto& x:controls){std::cout<<"["<<(x.passed?"PASS":"GAP ")<<"] "<<x.code<<" | "<<x.name<<"\n";std::cout<<"       Evidence: "<<x.evidence<<"\n";if(!x.passed)std::cout<<"       Action  : "<<x.remediation<<"\n";}
  std::cout<<"\nDOMAIN METRIC\n"<<metric.name<<": "<<metric.numerator<<"/"<<metric.denominator<<" "<<metric.unit<<"\nRatio: "<<r.ratio<<"%\n";
  std::cout<<"This score summarizes example evidence; it is not certification.\n";return 0;
 }catch(const std::exception& e){std::cerr<<"Assessment failed: "<<e.what()<<"\n";return 1;}
}
