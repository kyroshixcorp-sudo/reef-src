# Screenshots

GarageBand 10.4.15 on Reef (Linux, headless sway, grim), 2026-12-12. Files prefixed `fail-` show a failure.

- `garageband/01-welcome-essential-sounds.png`: first window, Essential Sounds Download
- `garageband/02-download-cancelled-alert.png`: after "Download Later": the Resume Later / Finish Download alert
- `garageband/03-project-chooser.png`: Choose a Project (sidebar labels overlap; at left a stray editor window that opened GarageBand's WhatsNew file)
- `garageband/fail-04-coremidi-error-1.png`: "Error in CoreMidi: 1" after choosing the empty project
- `garageband/05-create-new-track.png`: the new project's Create New Track sheet (MIDI / Drummer / Mic or Line / Guitar or Bass)
- `garageband/fail-06-unrecognized-presentError.png`: before commit 6e3a267, NSDocumentController presentError: was missing and GarageBand stopped
- `garageband/07-reopen-error-alert-presented.png`: after it, the same error (a removed recent project) is presented as an alert
- `garageband/08-midi-track-created.png`: Create made the Classic Electric Piano track with its Smart Controls
- `garageband/09-musical-typing-sounding.png`: Musical Typing playing the piano (C D E F G measured on the null sink)
- `garageband/10-recording-musical-typing.png`: recording (R): the LCD shows the record mark and the chord being played ("C add 9")
- `garageband/fail-11-playback-region-not-drawn.png`: playing the recording back (Space): the notes sound at their recorded times, but the track lane draws neither the region nor the track name
- `garageband/fail-12-playhead-hidden-still-empty.png`: the same with the playhead (MTKView) hidden: the arrange area under it is still empty, so it is not a Metal layer covering it
- `garageband/12-arrange-region-drawn.png`: with `+[NSView focusView]`: ruler, track name, lane and the recorded region with its notes
- `garageband/13-arrange-playback.png`: playing the recording back, the playhead crossing the region
- `garageband/14-track-lane-before-recording.png`: the new piano track before recording: ruler, grid, track name and lane
