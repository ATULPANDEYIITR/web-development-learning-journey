/* Day 110: CI/CD. Dependency-free C++17 readiness assessment.
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_110_ci_cd.cpp -o readiness_lab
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
    {"P01","Pull requests trigger automated validation",5,true,"The workflow runs on pull requests and pushes to the primary branch.","Define explicit pull_request and push triggers."},
    {"P02","Formatting, linting and tests run before packaging",5,true,"Quality gates execute before the artifact is published.","Fail the pipeline when lint or tests fail."},
    {"P03","Build artifacts are immutable and traceable",4,true,"The artifact records the source commit and build identifier.","Attach commit SHA, version and checksum metadata."},
    {"P04","Workflow permissions follow least privilege",5,false,"The sample workflow still grants broader token access than the job needs.","Set contents: read by default and grant deploy permissions only to the deploy job."},
    {"P05","Deployment uses protected environments",5,true,"Production deployment is associated with an approval-controlled environment.","Configure environment reviewers and deployment branch restrictions."},
    {"P06","Failure and rollback paths are documented",4,false,"A failed deployment is detected, but rollback is still a manual undocumented step.","Add health verification and a tested rollback command or workflow."},
};
const Metric metric{"Successful required pipeline stages",4,6,"stages"};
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
        std::cout<<"DAY 110: CI/CD | READINESS REPORT\n";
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
