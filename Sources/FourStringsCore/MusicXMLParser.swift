import Foundation

public enum MusicXMLError: Error {
    case unreadable
    case malformed(String)
}

/// Reads a single-part MusicXML score into a `Score`.
///
/// Import rule: notes marked `print-object="no"` are layout placeholders (the Bach archive files use
/// them to draw stem directions in two voices). They advance time but are never kept.
public final class MusicXMLParser: NSObject, XMLParserDelegate {

    public static func parse(url: URL) throws -> Score {
        guard let data = try? Data(contentsOf: url) else { throw MusicXMLError.unreadable }
        return try parse(data: data)
    }

    public static func parse(data: Data) throws -> Score {
        let delegate = MusicXMLParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else {
            throw MusicXMLError.malformed(parser.parserError?.localizedDescription ?? "unknown XML error")
        }
        return Score(title: delegate.title, divisions: max(1, delegate.divisions), bars: delegate.bars)
    }

    private struct NoteBuilder {
        var hidden = false
        var isRest = false
        var isChord = false
        var step: String?
        var alter = 0
        var octave: Int?
        var duration = 0
        var fingering: Int?
        var alternateFingering: Int?
        var bow: BowMark?
        var slurStarts = 0
        var slurStops = 0
        var tieStart = false
        var tieStop = false
        var fermata = false
    }

    private var stack: [String] = []
    private var text = ""
    private var title = ""
    private var divisions = 1
    private var bars: [ScoreBar] = []
    private var barNotes: [ScoreNote] = []
    private var barIndex = 0
    private var position = 0
    private var lastStart = 0
    private var current: NoteBuilder?
    private var fingeringIsAlternate = false
    private var nextID = 0

    private static let semitone: [String: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]

    public func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                       qualifiedName qName: String?, attributes: [String: String] = [:]) {
        stack.append(name)
        text = ""
        switch name {
        case "measure":
            barIndex += 1
            barNotes = []
            position = 0
            lastStart = 0
        case "note":
            current = NoteBuilder()
            current?.hidden = attributes["print-object"] == "no"
        case "rest":
            current?.isRest = true
        case "chord":
            current?.isChord = true
        case "slur":
            if attributes["type"] == "start" { current?.slurStarts += 1 }
            if attributes["type"] == "stop" { current?.slurStops += 1 }
        case "tied":
            if attributes["type"] == "start" { current?.tieStart = true }
            if attributes["type"] == "stop" { current?.tieStop = true }
        case "fermata":
            current?.fermata = true
        case "up-bow":
            current?.bow = .up
        case "down-bow":
            current?.bow = .down
        case "fingering":
            fingeringIsAlternate = attributes["alternate"] == "yes"
        default:
            break
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    public func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
                       qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = stack.count >= 2 ? stack[stack.count - 2] : ""
        switch name {
        case "movement-title", "work-title":
            if title.isEmpty { title = value }
        case "divisions":
            divisions = Int(value) ?? divisions
        case "step":
            if parent == "pitch" { current?.step = value }
        case "alter":
            if parent == "pitch" { current?.alter = Int((Double(value) ?? 0).rounded()) }
        case "octave":
            if parent == "pitch" { current?.octave = Int(value) }
        case "duration":
            let d = Int(value) ?? 0
            if parent == "note" { current?.duration = d }
            else if parent == "backup" { position -= d }
            else if parent == "forward" { position += d }
        case "fingering":
            if let f = Int(value) {
                if fingeringIsAlternate { current?.alternateFingering = f } else { current?.fingering = f }
            }
        case "note":
            finishNote()
        case "measure":
            finishBar()
        default:
            break
        }
        stack.removeLast()
        text = ""
    }

    private func finishNote() {
        guard let n = current else { return }
        current = nil
        let start = n.isChord ? lastStart : position
        if !n.isChord {
            lastStart = position
            position += n.duration
        }
        guard !n.hidden, !n.isRest, let step = n.step, let octave = n.octave,
              let semi = MusicXMLParser.semitone[step] else { return }
        let midi = 12 * (octave + 1) + semi + n.alter
        barNotes.append(ScoreNote(id: nextID, midi: midi, bar: barIndex, indexInBar: 0, start: start,
                                  duration: n.duration, isChordTone: n.isChord, fingering: n.fingering,
                                  alternateFingering: n.alternateFingering, bow: n.bow,
                                  slurStarts: n.slurStarts, slurStops: n.slurStops,
                                  tieStart: n.tieStart, tieStop: n.tieStop, fermata: n.fermata))
        nextID += 1
    }

    private func finishBar() {
        // Stable sort by start time so that notes from a second voice fall into place.
        let ordered = barNotes.enumerated().sorted { a, b in
            a.element.start != b.element.start ? a.element.start < b.element.start : a.offset < b.offset
        }.map { $0.element }
        var result: [ScoreNote] = []
        var index = 0
        for var note in ordered {
            if !note.isChordTone { index += 1 }
            note.indexInBar = max(1, index)
            result.append(note)
        }
        bars.append(ScoreBar(number: barIndex, notes: result))
        barNotes = []
    }
}
