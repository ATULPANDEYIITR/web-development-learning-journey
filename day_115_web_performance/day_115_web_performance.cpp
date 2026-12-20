/* Day 115: Web Performance. Dependency-free C++17 readiness assessment.
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_115_web_performance.cpp -o readiness_lab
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
{"V01","Largest Contentful Paint is within its target",5,true,"The representative page loads its main content within the selected budget.","Optimize the critical rendering path, server response and hero image."},
{"V02","Interaction to Next Paint is measured",5,false,"Interaction responsiveness has not yet been validated with representative field data.","Reduce long tasks, split expensive work and measure real interactions."},
{"V03","Cumulative Layout Shift is controlled",5,true,"Images and embedded areas reserve their dimensions before loading.","Set width and height or aspect-ratio for visual media."},
{"V04","Images and static assets are optimized",4,true,"Images use responsive sizes and suitable modern formats.","Generate appropriately sized AVIF/WebP assets and lazy-load off-screen media."},
{"V05","JavaScript is split and unused code is removed",4,true,"Route-level chunks reduce the initial bundle.","Analyze bundles and defer non-critical code."},
{"V06","Caching and performance budgets are monitored",4,false,"Cache policy is defined but not checked in continuous integration.","Set cache headers and enforce size and Web Vitals budgets in CI."},
};
const Metric metric{"Largest Contentful Paint / performance budget",2.1,2.5,"seconds"};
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
  std::cout<<"DAY 115: WEB PERFORMANCE | READINESS REPORT\n";
  std::cout<<"Weighted score : "<<r.score<<"%\nStatus         : "<<statusFor(r.score)<<"\n";
  std::cout<<"Controls       : "<<r.passed<<"/"<<controls.size()<<" passed\n";
  std::cout<<"Weight earned  : "<<r.earned<<"/"<<r.total<<"\n\nCONTROL EVIDENCE\n";
  for(const auto& x:controls){std::cout<<"["<<(x.passed?"PASS":"GAP ")<<"] "<<x.code<<" | "<<x.name<<"\n";std::cout<<"       Evidence: "<<x.evidence<<"\n";if(!x.passed)std::cout<<"       Action  : "<<x.remediation<<"\n";}
  std::cout<<"\nDOMAIN METRIC\n"<<metric.name<<": "<<metric.numerator<<"/"<<metric.denominator<<" "<<metric.unit<<"\nRatio: "<<r.ratio<<"%\n";
  std::cout<<"This score summarizes example evidence; it is not certification.\n";return 0;
 }catch(const std::exception& e){std::cerr<<"Assessment failed: "<<e.what()<<"\n";return 1;}
}
