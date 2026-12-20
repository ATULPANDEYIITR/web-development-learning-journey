/* Day 113: Cloud Fundamentals. Dependency-free C++17 readiness assessment.
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_113_cloud_fundamentals.cpp -o readiness_lab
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
    {"F01","Workloads are placed in an appropriate compute model",4,true,"The workload's runtime and scaling profile are documented.","Compare virtual machines, containers and serverless using workload requirements."},
    {"F02","Data storage matches access and durability needs",5,true,"Persistent records and static objects use suitable storage classes.","Separate transactional databases from object storage and define retention."},
    {"F03","Network boundaries and ingress are explicit",5,true,"Public ingress is limited to the load-balancer layer.","Place databases and internal services in private subnets."},
    {"F04","Availability design covers a failure domain",5,false,"The sample design depends on one availability zone.","Distribute critical workloads across independent zones and test failover."},
    {"F05","Identity and secret access follow least privilege",5,true,"Workloads use scoped identities rather than embedded long-lived keys.","Prefer short-lived workload identities and narrowly scoped policies."},
    {"F06","Monthly cost and budget alerts are defined",4,false,"Egress and managed-service charges are not included in the estimate.","Model compute, storage, requests, backup and data transfer, then configure alerts."},
};
const Metric metric{"Estimated monthly spend / budget",760,1000,"USD"};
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
        std::cout<<"DAY 113: CLOUD FUNDAMENTALS | READINESS REPORT\n";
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
