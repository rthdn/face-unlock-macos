<p align="center">
  <img src="docs/icon.png" width="128" alt="Face Unlock app icon">
</p>

<h1 align="center">Face Unlock for macOS</h1>

Unlock your Mac with the built-in webcam. Open the lid or wake the screen, look at the camera, and the Mac unlocks — no typing.

A personal learning project in Swift (AppKit, SwiftUI, AVFoundation, Vision, Core ML), built with the Command Line Tools only (no Xcode).

> [!WARNING]
> **This is not Face ID and it is much less secure.** A webcam sees a flat 2D image; it has no depth sensor and no secure hardware. The app adds liveness checks (blink detection and an anti-spoofing model) that stopped every photo and screen replay **in my own tests** — but those tests used one person, one iPad and one phone. A good enough attack (a better screen, a printed mask, a look-alike) may still get through. Use it on a Mac where convenience matters more than security, keep a strong login password, and read [Limitations](#limitations) first.
>
> Not affiliated with Apple. "Face ID" is a trademark of Apple Inc.

## How it works

1. A menu bar app runs in the background and listens for wake and unlock events.
2. When the screen wakes **and is locked**, it turns on the camera.
3. For every frame, Vision finds the face, its landmarks and the head pose.
4. **Identity:** FaceNet (converted to Core ML) turns the face into a 512-number embedding, compared with your enrolled embeddings by cosine similarity. Two consecutive scores ≥ 0.8 are required.
5. **Liveness**, while the face matches — either:
   - an **anti-spoofing** model (Minivision MiniFASNet, two models fused) scores the face as real (> 0.99) on 10 consecutive frames, or
   - you **blink** (eye aspect ratio from Vision landmarks) — unless anti-spoofing says the face is clearly fake, which stops a video of you blinking on a screen.
6. On pass, it reads your login password from the Keychain, checks the screen is still locked, and types it into the lock screen.
7. The camera turns off on unlock, on pass, or after 10 seconds.

Usually the Mac unlocks in 1–2 seconds without blinking; blinking is the fallback (for example when backlit).

## Features

- Menu bar app; Settings window (Face / Password / General) in the macOS 26 style
- **Enrollment like the iPhone:** look straight, then move your head in a circle; the ring fills by direction and tells you which way is still missing
- Anti-spoofing + blink liveness, tied to the matched face
- **Learns your face over time**, like Face ID: if a scan almost passes and you then unlock with your password, it remembers how you looked (light, glasses). Only after a password unlock, only when anti-spoofing is confident, at most 10 appearances, and you can reset them in Settings → Face
- Password stored in the Keychain, **checked against your login password before saving**; if you later change your Mac password, the app detects it once and stops typing the old one (at most one failed login)
- Start at login, logs in the unified log (`os.Logger`)
- Unit tests for the decision logic (Swift Testing)

## Privacy

- Everything stays on your Mac. No network access.
- Face data (embeddings, not photos) is stored in `~/Library/Application Support/FaceUnlock/face-profile.json` with permission `0600`. No camera images are saved.
- The password is stored in your login Keychain and read only at the moment it is typed. It is never logged.

## Requirements

- macOS 26 on a Mac with a built-in camera (tested on an Apple silicon MacBook Pro)
- Swift 6.3 (Command Line Tools are enough; Xcode is not needed)
- Python 3.13 to convert the models once
- An **Apple Development** signing certificate (free Apple ID is fine) — the app must be signed with a stable identity, otherwise the Keychain asks for permission on the lock screen and the unlock gets stuck

## Setup

### 1. Convert the models

The model weights are **not** in this repository; you download and convert them yourself.

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install torch torchvision "numpy<2.4" pillow requests tqdm coremltools "opencv-python-headless<5"
pip install facenet-pytorch --no-deps

# Face recognition (FaceNet, VGGFace2 weights) → models/FaceNet.mlpackage
python script/convert_facenet.py

# Anti-spoofing (Minivision) → models/AntiSpoofScale27.mlpackage, models/AntiSpoofScale40.mlpackage
git clone --depth 1 https://github.com/minivision-ai/Silent-Face-Anti-Spoofing.git ../Silent-Face-Anti-Spoofing
python script/convert_antispoof.py ../Silent-Face-Anti-Spoofing

# Install them where the app looks for them (compiled on first launch)
mkdir -p ~/Library/Application\ Support/FaceUnlock
cp -R models/*.mlpackage ~/Library/Application\ Support/FaceUnlock/
```

Without the anti-spoofing models the app still works, with blink detection only.

### 2. Build and install

```bash
./script/build_app.sh            # release build, sign, install to /Applications
open /Applications/FaceUnlock.app
```

The script signs with your `Apple Development` identity. If you have several, set `CODESIGN_IDENTITY`.

### 3. Permissions and settings

1. **Camera** — macOS asks on the first scan or enrollment.
2. **Accessibility** — needed to type the password: System Settings → Privacy & Security → Accessibility → add FaceUnlock.
3. Open **Settings** from the menu bar icon:
   - **Face** — Get Started, look straight, then move your head in a circle until the ring is complete.
   - **Password** — enter your Mac login password.
   - **General** — Start at Login.

Then lock the screen (or close the lid), wake it, and look at the camera.

## Limitations

- **2D camera.** See the warning above. Liveness was tested against: photos on a phone, photos and videos on an iPad (near and far, bright and dark room). Not tested: other screens, printed photos, masks, twins or relatives.
- **Learned appearances.** The strangers test (below) was run against the enrolled profile only. A profile that has learned several appearances is a bit easier for a look-alike to approach on average, and that margin was not re-measured for a long-learned profile. Use Reset in Settings → Face if you are unsure.
- **Anti-spoofing is not robust in general.** Published cross-dataset error rates for this kind of model are around 20–25 %. Another model I tried let iPad photos through. The thresholds here come from a small set of my own videos.
- **Face match threshold (0.8)** was chosen from the owner at the Mac camera vs. 5,749 strangers from the LFW dataset (highest stranger: 0.717–0.729, depending on the enrolled profile). If unlocking starts failing in different light, re-enroll in that light instead of lowering it.
- After a restart (FileVault) macOS always requires the typed password.
- Locking with Control+Command+Q without sleeping the display may not trigger a scan.

## Development

```bash
swift build              # compile
./script/test.sh         # unit tests (Swift Testing without Xcode needs extra framework paths)
/usr/bin/log stream --predicate 'subsystem == "com.rthdn.FaceUnlock"' --level info   # live logs
```

Analysis scripts in `script/` (Python): verify the FaceNet conversion, compare faces, and measure impostor scores against LFW.

## Credits and licenses

- **FaceNet:** [facenet-pytorch](https://github.com/timesler/facenet-pytorch) (MIT). The VGGFace2-trained weights have their own terms — check them before redistributing a converted model.
- **Anti-spoofing:** [Silent-Face-Anti-Spoofing](https://github.com/minivision-ai/Silent-Face-Anti-Spoofing) by Minivision (Apache-2.0). Its code and weights are not included here; `script/convert_antispoof.py` uses your own clone.
- The app icon is original artwork (no SF Symbols in the icon).

## License

The code in this repository is released under the [MIT License](LICENSE). The third-party models and weights listed above keep their own licenses.
