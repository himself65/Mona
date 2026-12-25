# Mona’s behavior state machine

[Motion](../Sources/Motion.swift) owns one cat’s movement, attention, stamina and input history. A **state** can produce several **poses**. For example, a resting cat can sit, groom or lie down. [Play](../Sources/Studio.swift) runs a separate simulation. Only the desktop cat participates in Across Macs.

## One frame

1. `update` reads monotonic seconds, pointer position, screen bounds, cat size, buttons and nap delay. AppKit points increase upward along Y. Zero yaw faces down the screen. Positive yaw turns right.
2. Account for the previous state’s stamina cost. A backward clock resets the simulation. For gaps over 300 ms, attribute 100 ms to the previous state and the remainder to rest.
3. Handle Bed visits in `visitBed`. Let `SocialBrain` observe the current contact and evaluate the need for space. A social action or an active treat uses `socialFrame` for the current tick. Otherwise combine sampled buttons, queued presses from `click` and `trigger`, and signed wheel deltas from `scroll`. Update gestures, sight and pursuit.
4. `resolve` proposes a state, pose and animation time. A search, pounce or trick can override it. Hover reactions require a settled cat. `enter` commits state changes and handles cleanup.
5. Update heading, gaze and stride. `present` returns a `Moment` with pose clocks and a blend weight for [LiveCat](../Sources/LiveCat.swift). When input interrupts a blend, preserve up to six layers of the visible pose, including gaze, gesture phase and heading. Metal blends the joints once per frame. The desktop keeps its active refresh rate until blending and turning finish.

Inspect a frame with `snapshot`. Launch the executable with `--inspect-mood` to add a live inspector to the Play tab. The inspector follows the practice cat and resets with the session. For replay, copy the entire `Motion` value to preserve pending input, gesture history and timers.

## Main transitions

```mermaid
stateDiagram-v2
    [*] --> resting
    resting --> locomotion: movement
    locomotion --> resting: settled
    resting --> sleeping: nap delay
    sleeping --> waking: movement
    waking --> resting: stretch complete
    waking --> locomotion: pursuit
    locomotion --> fatigued: stamina at or below 18%
    fatigued --> locomotion: stamina at or above 47%
    fatigued --> resting: settled
    locomotion --> circling: sustained arc
    fatigued --> circling: sustained arc
    circling --> locomotion: pointer leaves orbit
    circling --> resting: pointer stops
    circling --> dizzy: continued turns
    locomotion --> dizzy: rapid shaking
    dizzy --> recovering: fall complete
    recovering --> locomotion: pursuit
    recovering --> resting: settled
    resting --> interaction: input
    locomotion --> interaction: input
    interaction --> resting: settled
    interaction --> locomotion: pursuit
```

Clicks can interrupt rest, pursuit, circling, waking or recovery. During a 3.6 s dizzy episode, pointer movement, clicks, scrolling and volume changes cannot release the position lock. Then a 0.5 s recovery and a 1.2 s gesture cooldown start together. Circling also needs a pause over 450 ms to rearm.

## Petting and personal space

[TouchSense](../Sources/TouchSense.swift) measures the motion of the pointer itself. The renderer supplies the last projected joints in a 256-unit square. A yaw-based estimate covers the first frame and software rendering. A short approach gives Mona time to hold still. A stroke needs a reversal and at least 7 points or 10.5% of the sprite width, whichever is larger. A pointer parked on a moving cat adds no pressure. Selection, dragging and wheel input suspend touch sensing.

[SocialBrain](../Sources/Intent.swift) chooses one intent. [Emotion](../Sources/Emotion.swift) keeps affection, curiosity, irritation, arousal, comfort and startle separate from stamina. [Personality](../Sources/Personality.swift) sets stable preferences. [SocialMemory](../Sources/SocialMemory.swift) counts contact over ten seconds and retreats over a minute. It remembers invitations, interrupted rest and renewed approaches. An invitation makes the next few strokes easier to tolerate. An interrupted wash, a sensitive paw or a fast rub has the opposite effect.

| Intent | Visible cue and next decision |
| --- | --- |
| Inspect and enjoy | Pause, angle an ear, lean in and slow-blink. Chin, cheek, ear and back strokes change the posture. |
| Warn | At 0.55 irritation, twitch the ears, flick the tail, turn away and lift a paw. Withdrawing lets irritation fall. Continuing beyond 0.78 after at least 0.82 s of warning prompts a sidestep. |
| Sidestep and flee | Pick a bounded destination away from the approach and visible controls. Walk first. A renewed pursuit after gaining distance can trigger a short run. An exhausted cat still walks. |
| Alone and watch | Suppress ordinary click and scroll reactions while taking space. Sit, glance back and groom. After the quiet period and below 0.33 irritation, check the pointer again. |
| Return and invite | If the pointer has settled nearby and she has the energy and interest, walk toward a fixed perch. Lean in to ask for attention. A new movement can end the invitation. |
| Startle and ignore | A sudden stop at her back can produce a flinch. An irritated or tired cat may turn away from a click. |
| Play and lounge | Arousal can lead to a short pounce. On longer quiet intervals she can roll onto her side or invite a stroke. Fixed nap deadlines suppress these spontaneous choices. |

[Expression](../Sources/Expression.swift) layers eyelids, chin, lean, paw, ear, tail and torso motion on top of the current pose. The software atlas approximates these responses with existing frames. Only the desktop and Play simulations read their own touch history. The inspector shows the current intent and mood, recent contact, retreat count and remaining quiet time.

## Treats in Play

[The treat controller](../Sources/Treat.swift) receives one request from the Play button. The stage picks a point on the roomier side. Mona watches for 0.65 s, follows a curved approach, then draws the cracker toward her nose with the near paw. Eating starts only when she reaches the contact position. A short pause breaks up the bites. The final swallow increases comfort and affection once, then she sits up. Bed, explicit previews and new input can interrupt. The floating desktop never intercepts a click to feed her.

## Pursuit and stamina

[CompanionSpace](../Sources/CompanionSpace.swift) picks a perch about 0.76 cat widths from the pointer. It considers screen edges, the previous side, the direction of a pounce and any control bounds. A transparent 20 pt radius keeps the pointer visible when Mona crosses it. During intentional contact the clear center eases down to 4 pt so the rest of her face stays visible.

- **Following.** `Pursuit` samples the target 60–94 ms in the past, depending on attention. It filters jitter and waits for coherent movement of about 5.5 pt at the default size. Mona keeps moving after the pointer stops until she reaches her perch.
- **Braking and turning.** The controller limits the entire velocity vector, including diagonal movement. Reversals shed momentum first. At 78 pt, maximum speed is 600 pt/s and maximum acceleration is 3,000 pt/s². Ground speed selects creep, walk, trot, run or sprint with separate thresholds for speeding up and slowing down. Distance traveled advances the step cycle.
- **Fatigue.** At 18% stamina the speed limit drops to a quarter of normal and the fastest gait is a trot. Exhaustion clears at 47%. Automatic rest can take priority over pursuit.
- **Circling.** `Orbit` fits circles over several time windows and checks radius, fit error and consistent turning. Mona brakes near the center when possible. If it is too far away, she stops where momentum takes her. She turns at a limited rate with one step cycle per 90 degrees. After `1.28 + 0.54 × stamina` revolutions (stamina from 0 to 1), she spins in that direction and falls. A gentle shake can trigger purring.
- **Naps.** With **Automatic**, Mona sits after 1 s. If no grooming is due, she starts lying down at 2.2 s and sleeps at 4.3 s. During a wash the nap clock pauses at the seated stage. Choosing a fixed delay keeps that deadline. Choosing **Never** disables idle naps. A slow wake stretches for 2.8 s. A large or rapid movement shortens waking to about 260 ms.
- **Grooming.** The first automatic wash can start after 1.6 s of quiet or once a cursor reaction finishes. Mona licks a paw, wipes her ear, switches sides, then reclines to clean her coat. After the full 9.6 s routine, later pauses rotate through one ear, the coat and the other ear, with at least 36 s between starts. An early interruption allows a retry after 1.5 s. The desktop skips new washes when hidden behind Studio.
- **Fixed timers.** The 4.3 s and 5 s settings allow a single ear wash when time permits. Longer timers and **Never** allow the full routine after 2.8 s of quiet. Fixed settings space washes a minute apart. Small pointer drift and cursor changes leave the wash alone. Real movement, a click, scrolling or a trip to bed can interrupt it. **Groom** in the menu bar or Play starts a full wash on demand.

## Bed, Tricks and Reactions

These systems share the same clock and movement controller.

| Feature | Behavior |
| --- | --- |
| Bed (`Den`) | `away → returning → settling → asleep → emerging → away`. A manual request or automatic rest at exhaustion pins Mona to the bed’s display. The trip uses a four-beat walk with a slower pace when tired. Stride length and cadence follow the distance traveled. She slows at the cushion, turns and lies down. The trip can be canceled. Settling takes 1.2 s. Stamina recovers by 10 percentage points per second and she stays until recalled. Clicking the bed starts a 1.12 s stretch. Early recall defers automatic return until stamina reaches 47% again. |
| Sight (`Hunt`) | `tracking → checking → searching → spotted → tracking`. Rapid travel behind Mona within 145 ms can break eye contact. She scans from the last visible position until she sees the pointer again or 2.18 s elapse. A distant left click can start `pouncing`. The 550 ms jump lands on the near side of the target. |
| Tricks (`Rhythm`) | Button events and polls count once per press. Holding a button freezes the paw mid-tap. Holds, chords and sequences of up to six presses trigger seven tricks. New presses interrupt tricks. Dragging, text selection, scrolling, exhaustion and Bed visits take priority. |
| Scrolling (`Wheel`) | Signed travel on each axis drives head and ear motion. A quick flick can lift the near paw once. Release eases the gaze back, ignoring system momentum events. Scrolling while asleep only opens the eyes and lifts the chin. |
| Reactions (`Notice`) | React once after 160 ms of stable hover or 80 ms for an app switch. Brief signal loss does not replay the reaction. Text selection stays quiet until mouse-up. |

[PointerContext](../Sources/PointerContext.swift) combines cursor shape with optional Accessibility hints. [ElementSense](../Sources/ElementSense.swift) allows one request at a time on a serial queue. During a Bed visit the desktop stops sampling both sources. The bed has a small, nonactivating wake button. The surrounding artwork lets clicks pass through.

## Display crossings

On one Mac, `LocalCrossing` finds where the last pointer segment crossed the display edge. [EdgePath](../Sources/ScreenCrossing.swift) drives both local and paired crossings. `EdgeViewport` clips the artwork to one physical display. The landing stays clear of the Dock and menu bar. A reversal checks both axes and can start reentry from a partially clipped pose. Another local crossing waits for landing, then uses the latest pointer display.

Entry takes 530 ms, or 630 ms when exhausted. Forepaws touch down at 66%, hind paws at 73% and the body compresses most at 76%. The [Metal rig](../Renderer/Cat.metal) compensates for remaining travel to keep paws planted. The shadow stays on the ground and fades during flight. `Motion.cross` seeds the next pursuit from the landing point.

### Across Macs

[RelayModel](../Sources/RelayModel.swift) starts [RelayLink](../Sources/RelayLink.swift) when paired, enabled and running on the desktop. [RelayRoute](../Sources/RelayRoute.swift) decides which Mac displays Mona before each frame.

1. The pairing host starts with Mona. The peer hides both cat and bed. Each Mac observes its own pointer. The peer can request a transfer after 16 pt of displacement, or 5 pt over at least two movement samples near an edge.
2. Automatic departure waits for 85 ms of local stillness near an edge or 380 ms elsewhere. Moving back inside can cancel departure. Only a manual summons interrupts a Bed visit.
3. Once Mona clears the edge, the sender relinquishes ownership. The peer accepts only the next valid sequence number. Mona may briefly disappear before jumping in from the opposite edge. `Motion.adopt` retains stamina, exhaustion, attention, step phase and an optional bounded mood summary. Quiet time uses a remaining duration so the two Macs can have different clocks. Legacy peers can omit mood. Pointer coordinates, app identities and unfinished actions stay local.
4. Disconnecting restores independent local cats. Reconnecting resets the sequence and restores host ownership.

## Verification

Run [`./test.sh`](../test.sh) from the repository root. The [tests](../Tests/) cover pursuit at 30, 60 and 120 Hz, mixed-input replay, stroke speed and location, personal space, voluntary return, treats, gestures, sleep, Bed visits, sight, cursor and control handling, software frames, crossings and loopback transfers.

Metal tests check clipping, paw contact and shadows. Native cursor tests need a Quartz session with an active display. The script reports missing hardware coverage explicitly. The [desktop self-check](../Sources/Desktop.swift) requires a GUI and Metal. It activates the bed’s wake handler locally without sending input to other apps. Verifying Universal Control and Bonjour discovery requires two Macs.
