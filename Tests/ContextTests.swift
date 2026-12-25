import Foundation

@main struct ContextTests {
    static func main() {
        let pointers: [PointerKind:Interest] = [
            .arrow:.plain,.text:.text,.link:.link,.help:.help,.crosshair:.crosshair,
            .openHand:.palm,.closedHand:.grab,.resize:.resize,.forbidden:.forbidden,
            .copy:.copy,.move:.grab,.unknown:.plain
        ]
        let elements: [ElementKind:Interest] = [
            .none:.plain,.close:.close,.minimize:.minimize,.zoom:.zoom,.menuBar:.menu,
            .menuItem:.menu,.dock:.dock,.button:.button,.link:.link,.text:.text,.icon:.icon
        ]
        for p in PointerKind.allCases { precondition(PointerContext.interpret(p,.none) == pointers[p]) }
        for e in ElementKind.allCases {
            precondition(PointerContext.interpret(.arrow,e) == elements[e])
            precondition(PointerContext.interpret(.unknown,e) == elements[e])
            precondition(PointerContext.interpret(.text,e) == .text)
            precondition(PointerContext.interpret(.resize,e) == .resize)
            precondition(PointerContext.interpret(.forbidden,e) == .forbidden)
        }
        var ctx = PointerContext()
        func sample(_ p:PointerKind, _ e:ElementKind, _ t:Double, _ b:Int = 0) -> Interest {
            ctx.sample(p,hint:ElementHint(kind:e),now:t,buttons:b)
        }
        ctx.activated(now:1)
        precondition(sample(.arrow,.none,1.12) == .app)
        precondition(sample(.arrow,.none,1.9) == .plain)
        ctx.activated(now:2)
        precondition(sample(.link,.zoom,2.03) == .zoom)
        precondition(sample(.arrow,.none,2.3) == .plain)
        precondition(sample(.text,.text,3,1) == .text)
        precondition(sample(.link,.button,3.1,1) == .text)
        precondition(sample(.arrow,.none,3.2,1) == .text)
        precondition(sample(.link,.none,3.3) == .link)
        precondition(sample(.closedHand,.icon,4,1) == .grab)
        precondition(sample(.copy,.icon,4.1,1) == .copy)
        precondition(sample(.forbidden,.icon,4.2,1) == .forbidden)
        precondition(sample(.arrow,.none,4.3) == .plain)
        print("PASS cursor and element priority, switching apps, selection and drag retention")
    }
}
