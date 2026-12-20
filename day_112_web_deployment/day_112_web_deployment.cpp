/* Day 112: Web Deployment. Dependency-free C++17 readiness assessment.
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_112_web_deployment.cpp -o readiness_lab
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
    {"W01","Domain records point to the intended endpoint",5,true,"The A/AAAA or CNAME records match the current deployment target.","Verify authoritative DNS answers and document record ownership."},
    {"W02","HTTPS certificates are valid and renewed",5,true,"The certificate chain and hostname are verified.","Automate issuance and renewal and alert on expiry."},
    {"W03","HTTP redirects to HTTPS",4,true,"Plain HTTP requests are redirected without exposing application data.","Use a permanent redirect after verifying the HTTPS endpoint."},
    {"W04","The reverse proxy hides private upstream ports",5,true,"Only the proxy is public; the app listens on a private interface.","Bind application ports privately and restrict firewall ingress."},
    {"W05","Proxy limits and forwarding headers are configured",4,false,"Request-size limits and trusted forwarding-header rules need review.","Set body-size and timeout limits and trust forwarded headers only from known proxies."},
    {"W06","Deployment smoke tests verify user-visible routes",4,true,"The homepage and health endpoint are checked after release.","Run an external HTTPS smoke test and verify expected status and headers."},
};
const Metric metric{"Deployment smoke checks passed",5,6,"checks"};
struct Result{double score,ratio;int earned,total,passed;};
void validate(const std::vector<Control>& a,const Metric& m){
    if(a.empty())throw std::invalid_argument("At least one control is required");
    std::set<std::string> seen;
    for(const auto& x:a){
        if(x.code.empty()||!seen.insert(x.code).second)throw std::invalid_argument("Control codes must be unique");
        if(x.weight<=0)throw std::invalid_argument("Weight must be positive");
    }
    if(m.numerator<0||m.denominator<=0)throw std::invalid_argument("Invalid metric");
}
std::string statusFor(double s){
    if(s>=90)return "READY FOR REVIEW";
    if(s>=75)return "CONDITIONAL: REMEDIATE OPEN CONTROLS";
    return "BLOCKED: HIGH-PRIORITY WORK REQUIRED";
}
Result assess(const std::vector<Control>& a,const Metric& m){
    validate(a,m);int total=0,earned=0,passed=0;
    for(const auto& x:a){total+=x.weight;if(x.passed){earned+=x.weight;++passed;}}
    return {100.0*earned/total,100.0*m.numerator/m.denominator,earned,total,passed};
}
int main(){
    try{
        const Result r=assess(controls,metric);
        std::cout<<std::fixed<<std::setprecision(2);
        std::cout<<"DAY 112: WEB DEPLOYMENT | READINESS REPORT\n";
        std::cout<<"Weighted score : "<<r.score<<"%\n";
        std::cout<<"Status         : "<<statusFor(r.score)<<"\n";
        std::cout<<"Controls       : "<<r.passed<<"/"<<controls.size()<<" passed\n";
        std::cout<<"Weight earned  : "<<r.earned<<"/"<<r.total<<"\n\nCONTROL EVIDENCE\n";
        for(const auto& x:controls){
            std::cout<<"["<<(x.passed?"PASS":"GAP ")<<"] "<<x.code<<" | "<<x.name<<"\n";
            std::cout<<"       Evidence: "<<x.evidence<<"\n";
            if(!x.passed)std::cout<<"       Action  : "<<x.remediation<<"\n";
        }
        std::cout<<"\nDOMAIN METRIC\n"<<metric.name<<": "<<metric.numerator<<"/"<<metric.denominator<<" "<<metric.unit<<"\n";
        std::cout<<"Ratio: "<<r.ratio<<"%\nThis score summarizes sample evidence; it is not certification.\n";
        return 0;
    }catch(const std::exception& e){std::cerr<<"Assessment failed: "<<e.what()<<"\n";return 1;}
}
