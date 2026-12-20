/* Day 114: Production Deployment. Dependency-free C++17 readiness assessment.
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_114_production_deployment.cpp -o readiness_lab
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
    {"R01","The production artifact is the tested build",5,true,"The promoted artifact is created once and identified by its source commit.","Promote the same immutable artifact through staging and production."},
    {"R02","Environment configuration is external to the image",5,true,"Environment-specific values are injected at deployment time.","Keep secrets outside images, repositories and build logs."},
    {"R03","Readiness checks pass before traffic is shifted",5,true,"The new version passes health and dependency checks.","Check application readiness, database access and critical dependencies."},
    {"R04","Traffic rollout has measurable stop conditions",5,false,"The canary rollout has no explicit error-rate or latency threshold.","Define thresholds and automatically pause or roll back when they are exceeded."},
    {"R05","Database migrations support safe deployment order",4,true,"The schema change is designed for backward-compatible rollout.","Use expand-and-contract migrations and verify rollback limitations."},
    {"R06","Rollback procedure is tested",5,false,"The previous application artifact is available but rollback has not been rehearsed.","Run a rollback exercise and document data migration recovery steps."},
};
const Metric metric{"Healthy canary requests",998,1000,"requests"};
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
        std::cout<<"DAY 114: PRODUCTION DEPLOYMENT | READINESS REPORT\n";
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
