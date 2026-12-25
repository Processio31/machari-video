import SwiftUI
import MachariSuite
@main struct LiveTextApp:App {
    init(){
        #if DEBUG
        if ProcessInfo.processInfo.environment["MACHARI_SUITE_CHECK"]=="1" { suiteChecks();exit(0) }
        #endif
    }
    var body:some Scene {
        Window("Machari Live Text",id:"text"){ LiveTextPanel().frame(minWidth:760,minHeight:520).preferredColorScheme(.dark) }
            .defaultSize(width:1120,height:740)
    }
}
