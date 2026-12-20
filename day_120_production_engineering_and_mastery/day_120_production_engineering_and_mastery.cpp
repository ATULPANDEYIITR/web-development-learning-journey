/* Day 120: Production Engineering & Mastery. Dependency-free C++17 readiness assessment.
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_120_production_engineering_and_mastery.cpp -o readiness_lab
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
{"M01","Architecture and dependencies are documented",4,true,"The system diagram and important design decisions are available.","Record component owners, data flows and critical dependencies."},
{"M02","Security review covers application and infrastructure",5,true,"Authentication, authorization, secrets, dependencies and ingress are reviewed.","Track findings with severity, owner and remediation evidence."},
{"M03","Performance and capacity targets are verified",5,true,"Representative load and user-experience tests have results.","Retain test configuration, workload profile and measured limits."},
{"M04","Backups have been restored in a test exercise",5,false,"Backups exist, but a full restore has not been measured.","Restore into an isolated environment and record recovery time and data loss."},
{"M05","Incident runbooks and alert ownership are clear",4,true,"Critical alerts have a named owner and response steps.","Practice one incident scenario and update the runbook."},
{"M06","Release and portfolio evidence is reproducible",4,false,"The project is documented, but a clean-clone release walkthrough is incomplete.","Provide setup commands, test evidence, architecture notes and a clean deployment walkthrough."},
};
const Metric metric{"Production readiness controls verified",10,12,"controls"};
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
  std::cout<<"DAY 120: PRODUCTION ENGINEERING & MASTERY | READINESS REPORT\n";
  std::cout<<"Weighted score : "<<r.score<<"%\nStatus         : "<<statusFor(r.score)<<"\n";
  std::cout<<"Controls       : "<<r.passed<<"/"<<controls.size()<<" passed\n";
  std::cout<<"Weight earned  : "<<r.earned<<"/"<<r.total<<"\n\nCONTROL EVIDENCE\n";
  for(const auto& x:controls){std::cout<<"["<<(x.passed?"PASS":"GAP ")<<"] "<<x.code<<" | "<<x.name<<"\n";std::cout<<"       Evidence: "<<x.evidence<<"\n";if(!x.passed)std::cout<<"       Action  : "<<x.remediation<<"\n";}
  std::cout<<"\nDOMAIN METRIC\n"<<metric.name<<": "<<metric.numerator<<"/"<<metric.denominator<<" "<<metric.unit<<"\nRatio: "<<r.ratio<<"%\n";
  std::cout<<"This score summarizes example evidence; it is not certification.\n";return 0;
 }catch(const std::exception& e){std::cerr<<"Assessment failed: "<<e.what()<<"\n";return 1;}
}
