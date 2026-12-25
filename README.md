# Mona

Mona is a little desktop cat for macOS. She chases your cursor, leans into a gentle scratch and walks away when she’s had enough. Give her a little space and she may come back on her own.

[![Mona enjoys a scratch, flicks her tail, runs off, comes back and takes a treat.](Docs/Mona.gif)](Docs/Mona-5.0.mp4?raw=true)

[Download for Mac](https://github.com/himself65/Mona/releases/latest/download/Mona-macOS.zip) · [Release notes and checksum](https://github.com/himself65/Mona/releases/latest) · [Download the silent 5.0 demo · 40 seconds (MP4)](Docs/Mona-5.0.mp4?raw=true) · [How she moves](Docs/StateMachine.md)

**macOS 14 or later** · Apple silicon and Intel · English and Simplified Chinese

## Install

Unzip `Mona-macOS.zip`, move `Mona.app` to Applications and open it. Close the window to keep Mona on the desktop. Click the cat face in the menu bar to bring the window back.

The download is ad hoc signed and has no Apple notarization. macOS may block the first launch. You can [build from source](#build) with Xcode. To check the downloaded ZIP, save `SHA256SUMS` beside it and run `shasum -a 256 -c SHA256SUMS` in that folder.

## Play

- **Pet her.** Move the pointer slowly toward her forehead, then stroke back and forth without clicking. Try her cheek, chin or back. Watch her eyes, ears and tail. A stationary pointer does not count as petting.
- **Give her room.** A tail flick and a raised paw mean she has had enough. Stop and she can settle beside you. Keep petting and she will walk away. Follow her too closely and she may run. Leave the pointer still and she may come back on her own.
- **Offer a treat.** In **Play**, choose **Offer Treat**. Watch her pause, hurry over, pull the little fish cracker closer with a paw and take a few bites. Treats stay in the practice area. Give her time if she wants a break.
- **Chase.** Draw two tight circles. Mona turns in place, loses her balance and takes a moment to recover. A distant click makes her crouch and pounce.
- **Scroll.** Mona watches the page move. A quick flick can make her reach for it once. If she is asleep, she just peeks. You can still choose **Roll** in **Play**.
- **Rest.** Choose **Go to Bed** for quiet time. At 18% energy she can also head home on her own. She walks to her bed and slows down as she reaches it. Click her bed to wake her.
- **Groom.** Leave the pointer still and Mona will wash her face and groom her coat before her first nap. Later she sometimes just wipes one ear. For the full routine anytime, choose **Groom** from the menu bar cat or the **Play** tab. **Settings → Nap after inactivity → Automatic** gives her time to finish.
- **Explore.** In **Play**, throw the ball of yarn. In **Moves**, step through the animation frames or inspect the skeleton. The practice area has its own energy meter.

The floating cat lets clicks through to the app underneath. Use the **Tricks** practice area for these gestures.

| Try this | Mona’s response |
| --- | --- |
| Three left clicks | Knead |
| Three right clicks | Peekaboo |
| Left, left, right or right, right, left | Air Swat |
| Alternate left and right four times | Wiggle |
| Briefly hold both buttons and release | Hug |
| Hold left for about 0.75 seconds and release | Bounce |
| Six quick left clicks | Roll Over |

## Across displays

On one Mac, move between displays and Mona jumps across the edge. You can also preview the jump from **Mona Across Macs** without pairing.

For two Macs, the experimental handoff needs Universal Control, the same local network and Mona running on both Macs. In **Mona Across Macs**, choose **Create Code** on one Mac and paste it on the other Mac, then choose **Join**. Allow local network access if prompted. Keep the pairing code private.

Each Mac observes pointer motion independently. Fast reversals or using both mice at once can confuse the handoff. Choose **Bring Mona Here** to recover. The film uses simulated desktops to show the behavior.

## Privacy

Mona runs locally. She observes pointer movement, clicks, scrolling and app switches. Touch history stays in memory and expires automatically. Mona does not need screen recording or a microphone.

- **Reactions** can use Accessibility to recognize window buttons, menus and Dock icons. This is off by default. The app requests control roles and geometry without reading text or sending clicks.
- **Mona Across Macs** is opt-in. Bonjour discovers the other Mac. A paired connection carries handoff requests, edge information, physical state, mood levels, remaining quiet time and heartbeats over TLS. Pointer paths and screen contents stay on each Mac. Choose **Forget Pairing** on both devices to remove the pairing.
- A custom meow and the pairing key are stored in the local Application Support folder. Keep both out of bug reports.

## Build

Use a Mac with Xcode and its command line tools. From the repository root, run

```sh
./test.sh
./build.sh "$PWD/.build/Mona.app"
open .build/Mona.app
```

The default build targets the host architecture. The [Metal renderer](Renderer/Cat.metal) animates the rig in real time. The bundled sprite sheets provide a fallback when Metal is unavailable. The test script reports any missing graphics or display coverage.

Run `./scripts/package.sh` to build a universal ZIP and checksum under `.build/release`. The script checks both architectures and verifies the extracted app signature. To sign and notarize a local release, set both `MONA_SIGN_IDENTITY` and `MONA_NOTARY_PROFILE` to an existing Developer ID Application identity and a configured notarytool keychain profile.

## Automation

[CI](.github/workflows/ci.yml) tests pull requests and pushes to `main`. Pushing a version tag matching `CFBundleShortVersionString` in [Info.plist](Info.plist), such as `v5.0`, runs the tests and publishes the verified ZIP and SHA-256 checksum to GitHub Releases. The hosted workflow uses an ad hoc signature.

Open [site/index.html](site/index.html) locally or run `python3 -m http.server 8000 --bind 127.0.0.1 --directory site`. The [Pages workflow](.github/workflows/pages.yml) skips private repositories. On a public repository with GitHub Actions selected as the Pages source, deploy manually or push a site change to `main`.

## Credits

Mona is an independent hobby project inspired by [Cat cursor](https://cat-cursor-xi.vercel.app/#sheet) by **Bitan Paul ([@bitan_builds](https://x.com/bitan_builds/status/2136065279038029899))**. The original animation sheet informed the gestures. Mona’s character, renderer and behavior are implemented separately.

The website uses [Nunito](site/assets/Nunito-OFL.txt) under the SIL Open Font License 1.1.
