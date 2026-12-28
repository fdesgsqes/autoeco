import Foundation
@main struct Tests {
 static func main() {
    precondition(Indicator.select(low:false,charging:false,watts:nil) == .hidden)
    precondition(Indicator.select(low:true,charging:false,watts:nil) == .leaf)
    precondition(Indicator.watts(mV:12000,mA:2500) == 30)
    precondition(Indicator.watts(mV:12000,mA:-351) == nil)
    for low in [true,false] {
        for (watts,n) in [(19.9,1),(20.0,2),(44.9,2),(45.0,3),(80.0,3)] {
            precondition(Indicator.select(low:low,charging:true,watts:watts) == .charging(n))
        }
        precondition(Indicator.select(low:low,charging:true,watts:nil) == .charging(0))
    }
    print("Indicateurs, priorité de charge et conversion en watts OK")
    var policy = Policy()
    for (n,ac,result) in [(80,false,false),(31,false,false),(30,false,false),(29,false,true),(10,false,true),(15,true,false),(100,true,false)] {
        let r = Reading(percent:n,ac:ac)
        for actual in [true,false] {
            precondition(policy.decide(r,actual:actual,enabled:true,limit:30,offOnAC:true) == (actual == result ? nil : result))
        }
        print(n,ac,result,"OK")
    }
    let r = Reading(percent:42,ac:false)
    func check(_ enabled:Bool=true,_ resume:Bool=false,_ external:Bool=false)->Bool? {
        policy.decide(r,actual:false,enabled:enabled,limit:50,offOnAC:true,resume:resume,external:external)
    }
    precondition(check(false)==nil && check()==true && check(true,false,true)==nil && check()==nil && check(true,true)==true)
    precondition(Reading(percent:15,ac:true).target(limit:30,offOnAC:false)==true)
    precondition(policy.decide(nil,actual:false,enabled:true,limit:30,offOnAC:true)==nil)
    print("Pause, reprise, seuil, secteur facultatif, indisponibilité et priorité manuelle OK")
 }
}
