import Foundation

public enum BowMark: String, Sendable {
    case down, up
}

/// One sounding note of a score. Hidden layout notes from the source file are never stored.
public struct ScoreNote: Identifiable, Hashable, Sendable {
    public let id: Int
    public var midi: Int
    /// 1-based bar index within the piece.
    public var bar: Int
    /// 1-based position among the bar's notes, in time order. Chord tones share their root's start.
    public var indexInBar: Int
    /// Start within the bar, in divisions.
    public var start: Int
    public var duration: Int
    public var isChordTone: Bool
    public var fingering: Int?
    public var alternateFingering: Int?
    public var bow: BowMark?
    public var slurStarts: Int
    public var slurStops: Int
    public var tieStart: Bool
    public var tieStop: Bool
    public var fermata: Bool

    public var name: String { PitchMath.name(midi: midi) }
}

public struct ScoreBar: Sendable {
    public var number: Int
    public var notes: [ScoreNote]
}

public struct Score: Sendable {
    public var title: String
    /// Divisions per quarter note.
    public var divisions: Int
    public var bars: [ScoreBar]

    public var notes: [ScoreNote] { bars.flatMap { $0.notes } }
    public var lowestMidi: Int? { notes.map { $0.midi }.min() }
    public var highestMidi: Int? { notes.map { $0.midi }.max() }
}
