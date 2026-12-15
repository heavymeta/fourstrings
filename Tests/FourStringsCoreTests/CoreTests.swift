import XCTest
@testable import FourStringsCore

final class CoreTests: XCTestCase {

    private func score(_ file: String) throws -> Score {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try MusicXMLParser.parse(url: root.appendingPathComponent("Scores").appendingPathComponent(file))
    }

    func testPreludeWithBeckerMarkings() throws {
        let s = try score("BWV 1007 Prelude - Becker fingering.musicxml")
        XCTAssertEqual(s.bars.count, 42)
        XCTAssertEqual(s.bars[0].notes.count, 16)
        XCTAssertEqual(s.bars[0].notes[0].midi, 43)            // G2
        XCTAssertEqual(s.bars[0].notes[0].bow, .down)
        XCTAssertEqual(s.bars[32].notes[8].midi, 55)           // bar 33, note 9 is G3
        XCTAssertEqual(s.bars[32].notes[8].fingering, 1)
        XCTAssertEqual(s.bars[41].notes.count, 3)              // final chord
        XCTAssertEqual(s.notes.filter { $0.fingering != nil }.count, 74)
        XCTAssertEqual(s.notes.filter { $0.alternateFingering != nil }.count, 3)
        XCTAssertEqual(s.notes.map { $0.slurStarts }.reduce(0, +), 74)
        XCTAssertEqual(s.lowestMidi, 36)                       // open C
        XCTAssertEqual(s.highestMidi, 67)                      // G4
    }

    func testArchiveFileDropsHiddenNotes() throws {
        let s = try score("BWV 1007 - archive original.musicxml")
        XCTAssertEqual(s.bars.count, 221)
        for bar in 32...35 {
            XCTAssertEqual(s.bars[bar].notes.count, 16, "bar \(bar + 1)")
        }
        XCTAssertEqual(s.bars[32].notes[8].midi, 55)           // G3, not the hidden F#3
    }

    func testYINFindsOpenStrings() {
        let sampleRate = 48_000.0
        let yin = YIN(sampleRate: sampleRate)
        for target in [65.41, 98.0, 146.83, 220.0, 392.0] {
            let frame = (0..<4096).map { i -> Float in
                let t = Double(i) / sampleRate
                return Float(0.3 * sin(2 * .pi * target * t) + 0.1 * sin(2 * .pi * 2 * target * t))
            }
            let estimate = yin.estimate(frame)
            XCTAssertNotNil(estimate, "\(target) Hz")
            if let f = estimate?.frequency {
                XCTAssertEqual(f, target, accuracy: target * 0.003, "\(target) Hz")
            }
        }
    }

    func testPitchNames() {
        XCTAssertEqual(PitchMath.name(midi: 36), "C2")
        XCTAssertEqual(PitchMath.name(midi: 57), "A3")
        let n = PitchMath.nearest(frequency: 222)
        XCTAssertEqual(n.name, "A3")
        XCTAssertEqual(n.cents, 15.67, accuracy: 0.1)
    }
}
