# Mechanical shutter recording

- File: `mechanical-shutter.wav`
- Creator: chrisvink
- Original title: “shutter click canon eos 5D mark ii or iii.wav”
- Creator's original source: https://freesound.org/people/chrisvink/sounds/270435/
- License: CC0 1.0 Universal, https://creativecommons.org/publicdomain/zero/1.0/
- Retrieved: 2026-12-04
- Public HQ preview used: https://cdn.freesound.org/previews/270/270435_3177988-hq.mp3
- The creator identifies this as a Canon 5D recording made with a Sennheiser MKE 40-EW microphone and Sony PMW-EX3 recorder.
- Processing for Wildlife: decoded the public HQ preview, converted to 48 kHz mono 16-bit PCM and reduced peak amplitude to 0.65. Duration: 0.164458 s (7894 frames).
- The app repeats this single real recording at the estimated shooting cadence. It does not claim to contain an original recording of the EOS R5 or of the user's actual burst.

CC0 permits copying, modification and redistribution, including commercial use. The attribution is retained for provenance even though CC0 does not require it.

## Sports burst timbre

The additional **Rajada esportiva (tipo R1)** option is original procedural synthesis in `Audio.swift`: a 22 ms double impulse, filtered deterministic noise, short descending resonances and an amplitude envelope with zero-valued endpoints. Peak amplitude is limited to 0.60 before the user's volume setting. No third-party sound recording is embedded in this option, and it is not an official Canon recording or a measured reproduction of the R1 sound.

The UI references the style of audible feedback used with electronic shutters. Canon's EOS R1 manual documents shutter beeps and volume settings; its maximum continuous rate is approximately 40 images/s with the electronic shutter and 12 images/s with the mechanical shutter. Wildlife keeps the cadence inferred from the connected camera and the user's existing cadence setting; selecting this timbre does not set the camera to 40 fps.

- Canon EOS R1, Shutter Mode: https://cam.start.canon/en/C018/manual/html/UG-03_Shooting-1_0330.html
- Canon EOS R1, Volume: https://cam.start.canon/en/C018/manual/html/UG-07_Set-up_0160.html
- Canon EOS R1, Specifications: https://cam.start.canon/pt/C018/manual/html/UG-10_Reference_0090.html
