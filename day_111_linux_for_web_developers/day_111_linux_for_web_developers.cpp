/* Day 111: Linux for Web Developers. Dependency-free C++17 readiness assessment.
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_111_linux_for_web_developers.cpp -o readiness_lab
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
    {"L01","Application files have a dedicated owner and group",4,true,"The service account owns only the files it needs.","Use a dedicated service user and avoid running applications as root."},
    {"L02","Sensitive files use restrictive permissions",5,true,"Environment and private key files are not readable by all users.","Apply least-privilege permissions such as 600 for private keys."},
    {"L03","The service is supervised and restarts safely",5,true,"The service manager tracks the application process.","Use systemd or an equivalent supervisor with restart limits."},
    {"L04","Remote access uses key-based authentication",5,false,"Password-based SSH access has not yet been disabled.","Install public keys, verify access, then disable password login where policy permits."},
    {"L05","Logs are retained and searchable",4,true,"Service logs include timestamps and can be queried by unit.","Use journald or centralized logging with a defined retention policy."},
    {"L06","Open ports and running processes are reviewed",4,true,"The host exposes only documented service ports.","Inspect listening sockets and disable unused services."},
};
const Metric metric{"Linux hardening controls passed",5,6,"controls"};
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
        std::cout<<"DAY 111: LINUX FOR WEB DEVELOPERS | READINESS REPORT\n";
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
