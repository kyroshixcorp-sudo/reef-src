# Screenshots

GarageBand 10.4.15 on Reef (Linux, headless sway, grim), 2026-12-12. Files prefixed `fail-` show a failure.

- `garageband/01-welcome-essential-sounds.png`: first window, Essential Sounds Download
- `garageband/02-download-cancelled-alert.png`: after "Download Later": the Resume Later / Finish Download alert
- `garageband/03-project-chooser.png`: Choose a Project (sidebar labels overlap; at left a stray editor window that opened GarageBand's WhatsNew file)
- `garageband/fail-04-coremidi-error-1.png`: "Error in CoreMidi: 1" after choosing the empty project
- `garageband/05-create-new-track.png`: the new project's Create New Track sheet (MIDI / Drummer / Mic or Line / Guitar or Bass)
- `garageband/fail-06-unrecognized-presentError.png`: before commit 6e3a267, NSDocumentController presentError: was missing and GarageBand stopped
- `garageband/07-reopen-error-alert-presented.png`: after it, the same error (a removed recent project) is presented as an alert
