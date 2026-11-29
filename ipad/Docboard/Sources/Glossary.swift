import SwiftUI

// Plain-English meanings of the film terms Docboard uses. The Mac app has the same text in
// mac/src/renderer/src/glossary.js — keep the two in step.

extension FootageType {
    var meaning: String {
        switch self {
        case .interview: return "A planned conversation with someone on camera. They usually sit and answer questions from off screen."
        case .broll: return "Supporting footage of places, actions and details. It plays over interviews or narration to show what’s being talked about."
        case .archival: return "Material someone else filmed or photographed earlier: old film, news footage, photos, home video. It usually has to be licensed."
        case .verite: return "Real life filmed as it happens, without directing the people in it. The camera observes and follows."
        case .recreation: return "A staged re-enactment of something that happened, often shown in part (hands, silhouettes, details) or stylised."
        case .graphic: return "Made rather than filmed: maps, charts, titles, text on screen, animation."
        }
    }
}

extension Framing {
    var displayName: String {
        switch self {
        case .EWS: return "Extreme wide shot"
        case .WS: return "Wide shot"
        case .MS: return "Medium shot"
        case .MCU: return "Medium close-up"
        case .CU: return "Close-up"
        case .ECU: return "Extreme close-up"
        case .Aerial: return "Aerial shot"
        case .POV: return "Point-of-view shot"
        case .Insert: return "Insert shot"
        }
    }
    var meaning: String {
        switch self {
        case .EWS: return "A vast view (a landscape, a city, a building) where people are tiny or absent. Shows where we are."
        case .WS: return "The whole person from head to toe, with their surroundings."
        case .MS: return "A person from about the waist up. Shows body language and a little of the place."
        case .MCU: return "From the chest or shoulders up. The usual framing for interviews."
        case .CU: return "The face fills most of the frame. Used for emotion and reactions."
        case .ECU: return "One small detail fills the frame: eyes, hands, an object."
        case .Aerial: return "Filmed from high above, by drone, helicopter or a high vantage point."
        case .POV: return "What a person sees, as if we’re looking through their eyes."
        case .Insert: return "A close shot of a detail (a sign, a letter, a hand on a door) cut into a scene."
        }
    }
}

extension CameraMove {
    var meaning: String {
        switch self {
        case .Static: return "The camera doesn’t move, usually on a tripod."
        case .Pan: return "The camera turns left or right from one spot."
        case .Tilt: return "The camera tips up or down from one spot."
        case .Dolly: return "The whole camera glides on a track or wheels, toward, away from or alongside the subject."
        case .Handheld: return "The camera is held by the operator. A little shaky, feels close and immediate."
        case .Gimbal: return "Handheld on a stabiliser, so it moves freely but stays smooth."
        case .Drone: return "A flying camera, for moving shots from the air."
        case .Zoom: return "The lens pushes in or pulls out while the camera stays put."
        }
    }
}

extension ShotStatus {
    var meaning: String {
        switch self {
        case .planned: return "Not filmed or found yet."
        case .captured: return "Filmed, or the material is in hand."
        case .clearance: return "We have it, but still need permission or a licence before it can be used: archival, music, people or locations."
        }
    }
}

extension Aspect {
    var meaning: String {
        switch self {
        case .wide: return "Standard widescreen for TV, streaming and the web."
        case .flat: return "Slightly wider cinema frame."
        case .scope: return "Very wide cinema frame, often called “scope”."
        case .academy: return "Squarer frame, like old TV and early film."
        case .vertical: return "Tall frame for phones and social media."
        }
    }
}

enum Glossary {
    static let soundTerms: [(String, String)] = [
        ("V.O.", "Voice-over: a voice we hear while seeing something else, like an interview playing over B-roll."),
        ("Narrator", "A voice that tells the story, usually recorded separately."),
        ("Sync", "Sound recorded at the same time as the picture, such as people talking on camera."),
        ("SFX", "Sound effects: footsteps, wind, a door, added or heightened in the edit."),
        ("Music in / out", "Where a piece of music starts or stops."),
        ("Room tone", "The quiet background sound of a place, used to smooth edits."),
        ("Ducked", "Turned down under something more important, like music under a voice.")
    ]
    static let otherTerms: [(String, String)] = [
        ("Sequence", "A group of shots that make one scene or chapter of the film."),
        ("Duration", "How many seconds the shot stays on screen."),
        ("Timecode", "A shot’s position in the film, in minutes:seconds from the start."),
        ("Runtime", "The total length of the film, adding up every shot."),
        ("Thirds", "Guide lines that split the frame into thirds. Placing key things on the lines often looks balanced.")
    ]
}

/// One line under a chip group: what the selected value means.
struct TermNote: View {
    var term: String
    var meaning: String
    var body: some View {
        (Text(term + "  ").font(F.ui(13, .bold)).foregroundColor(T.ink2) + Text(meaning).font(F.ui(13)).foregroundColor(T.ink3))
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .transition(.opacity)
    }
}

/// "Shot terms": every term with its meaning.
struct GlossarySheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "character.book.closed").font(.system(size: 19, weight: .medium)).foregroundStyle(T.accent)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(T.accentTint))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Shot terms").font(F.serif(26, .medium)).foregroundStyle(T.ink)
                    Text("What each label in Docboard means, in plain words.").font(F.ui(13.5)).foregroundStyle(T.ink3)
                }
                Spacer(minLength: 8)
                IconButton(symbol: "xmark", iconSize: 16, label: "Close") { dismiss() }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    group("Footage: what kind of material", FootageType.allCases.map { ($0.rawValue, nil, $0.meaning, Optional($0.color)) })
                    group("Framing: how much the frame shows", Framing.allCases.map { ($0.rawValue, Optional($0.displayName), $0.meaning, nil) })
                    group("Camera movement", CameraMove.allCases.map { ($0.rawValue, nil, $0.meaning, nil) })
                    group("Status", ShotStatus.allCases.map { ($0.label, nil, $0.meaning, Optional($0.color)) })
                    group("Audio shorthand", Glossary.soundTerms.map { ($0.0, nil, $0.1, nil) })
                    group("Frame aspect: the shape of the picture", Aspect.allCases.map { ($0.rawValue, nil, $0.meaning, nil) })
                    group("Other words", Glossary.otherTerms.map { ($0.0, nil, $0.1, nil) })
                }
                .padding(.horizontal, 20).padding(.bottom, 24)
            }
        }
        .background(T.paper)
        .presentationSizing(.form)
    }

    private func group(_ title: String, _ rows: [(String, String?, String, Color?)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).label11()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        HStack(spacing: 6) {
                            if let c = r.3 { Circle().fill(c).frame(width: 8, height: 8) }
                            Text(r.0).font(F.mono(13, .semibold)).foregroundStyle(T.ink)
                        }
                        .frame(width: 128, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            if let long = r.1 { Text(long).font(F.ui(14, .bold)).foregroundStyle(T.ink) }
                            Text(r.2).font(F.ui(14)).foregroundStyle(T.ink2).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    if i < rows.count - 1 { Divider().overlay(T.line).padding(.leading, 14) }
                }
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.surface2))
        }
    }
}
