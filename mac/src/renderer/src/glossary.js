// Plain-English meanings of the film terms Docboard uses. The iPad app has the same text in
// ipad/Docboard/Sources/Glossary.swift — keep the two in step.

export const FOOTAGE = {
  'Interview': 'A planned conversation with someone on camera. They usually sit and answer questions from off screen.',
  'B-roll': 'Supporting footage of places, actions and details. It plays over interviews or narration to show what’s being talked about.',
  'Archival': 'Material someone else filmed or photographed earlier: old film, news footage, photos, home video. It usually has to be licensed.',
  'Vérité': 'Real life filmed as it happens, without directing the people in it. The camera observes and follows.',
  'Re-creation': 'A staged re-enactment of something that happened, often shown in part (hands, silhouettes, details) or stylised.',
  'Graphic': 'Made rather than filmed: maps, charts, titles, text on screen, animation.'
}

export const FRAMING = {
  EWS: ['Extreme wide shot', 'A vast view (a landscape, a city, a building) where people are tiny or absent. Shows where we are.'],
  WS: ['Wide shot', 'The whole person from head to toe, with their surroundings.'],
  MS: ['Medium shot', 'A person from about the waist up. Shows body language and a little of the place.'],
  MCU: ['Medium close-up', 'From the chest or shoulders up. The usual framing for interviews.'],
  CU: ['Close-up', 'The face fills most of the frame. Used for emotion and reactions.'],
  ECU: ['Extreme close-up', 'One small detail fills the frame: eyes, hands, an object.'],
  Aerial: ['Aerial shot', 'Filmed from high above, by drone, helicopter or a high vantage point.'],
  POV: ['Point-of-view shot', 'What a person sees, as if we’re looking through their eyes.'],
  Insert: ['Insert shot', 'A close shot of a detail (a sign, a letter, a hand on a door) cut into a scene.']
}

export const MOVES = {
  Static: 'The camera doesn’t move, usually on a tripod.',
  Pan: 'The camera turns left or right from one spot.',
  Tilt: 'The camera tips up or down from one spot.',
  Dolly: 'The whole camera glides on a track or wheels, toward, away from or alongside the subject.',
  Handheld: 'The camera is held by the operator. A little shaky, feels close and immediate.',
  Gimbal: 'Handheld on a stabiliser, so it moves freely but stays smooth.',
  Drone: 'A flying camera, for moving shots from the air.',
  Zoom: 'The lens pushes in or pulls out while the camera stays put.'
}

export const STATUS = {
  Planned: 'Not filmed or found yet.',
  Captured: 'Filmed, or the material is in hand.',
  Clearance: 'We have it, but still need permission or a licence before it can be used: archival, music, people or locations.'
}

export const ASPECT = {
  '16:9': 'Standard widescreen for TV, streaming and the web.',
  '1.85:1': 'Slightly wider cinema frame.',
  '2.39:1': 'Very wide cinema frame, often called “scope”.',
  '4:3': 'Squarer frame, like old TV and early film.',
  '9:16': 'Tall frame for phones and social media.'
}

export const SOUND = [
  ['V.O.', 'Voice-over: a voice we hear while seeing something else, like an interview playing over B-roll.'],
  ['Narrator', 'A voice that tells the story, usually recorded separately.'],
  ['Sync', 'Sound recorded at the same time as the picture, such as people talking on camera.'],
  ['SFX', 'Sound effects: footsteps, wind, a door, added or heightened in the edit.'],
  ['Music in / out', 'Where a piece of music starts or stops.'],
  ['Room tone', 'The quiet background sound of a place, used to smooth edits.'],
  ['Ducked', 'Turned down under something more important, like music under a voice.']
]

export const OTHER = [
  ['Sequence', 'A group of shots that make one scene or chapter of the film.'],
  ['Duration', 'How many seconds the shot stays on screen.'],
  ['Timecode', 'A shot’s position in the film, in minutes:seconds from the start.'],
  ['Runtime', 'The total length of the film, adding up every shot.'],
  ['Thirds', 'Guide lines that split the frame into thirds. Placing key things on the lines often looks balanced.']
]
