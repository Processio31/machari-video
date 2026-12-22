import XCTest
import AVFoundation
import CueATEM
@testable import CueVideo

final class StudioBusTests: XCTestCase {
    func testPreviewDoesNotChangeProgramUntilCut() {
        let bus = StudioBus()
        let a = StudioInput.camera(PTZCamera())
        let b = StudioInput.camera(PTZCamera())
        bus.preview = a
        XCTAssertNil(bus.live)
        bus.take(fade: false)
        bus.preview = b
        XCTAssertEqual(bus.live?.id, a.id)
        bus.take(fade: false)
        XCTAssertEqual(bus.live?.id, b.id)
        XCTAssertEqual(bus.preview?.id, a.id)
        bus.take(fade: false, black: true)
        XCTAssertNil(bus.live)
        XCTAssertEqual(bus.preview?.id, b.id)
    }

    func testFadeBlocksAnotherCut() {
        let bus = StudioBus()
        let first = StudioInput.camera(PTZCamera())
        bus.preview = first
        bus.take(fade: true)
        bus.preview = .camera(PTZCamera())
        bus.take(fade: false)
        XCTAssertEqual(bus.live?.id, first.id)
    }

    func testMasterAndMusicMutePreserveLevels() {
        let bus = StudioBus()
        bus.master = 0.5
        bus.bed = 0.4
        XCTAssertEqual(bus.music.volume, 0.2, accuracy: 0.001)
        bus.muted = true
        XCTAssertEqual(bus.music.volume, 0)
        bus.muteBed = true
        bus.muted = false
        XCTAssertEqual(bus.music.volume, 0)
        bus.muteBed = false
        XCTAssertEqual(bus.music.volume, 0.2, accuracy: 0.001)
    }
}
