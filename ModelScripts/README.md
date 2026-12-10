# Gene and Helix model scripts

Place both scripts directly under the imported Gene and Helix character model:

```text
GeneAndHelix (Model)
├── HumanoidRootPart
├── imported skinned meshes and bones
├── SidekickHeadLook (Script, RunContext = Client)
└── SidekickMonologue (Script, RunContext = Server or Legacy)
```

- `SidekickHeadLook.client.luau` controls nearby-player head tracking, random
  independent blinks, and speaker-specific jaw motion.
- `SidekickMonologue.server.luau` selects a nearby player and opens a temporary
  response-free line through the existing `DialogService` and `DialogUI`.

The server script defaults to one line every 12–24 seconds while a living player
is within 40 studs. The client script looks for the exact imported bones
`Head_L`, `Head_R`, `Jaw_L`, `Jaw_R`, `Eye_L.L`, `Eye_R.L`, `Eye_L.R`, and
`Eye_R.R`.

## Optional model attributes

Speech:

- `SidekickSpeechRange` (number, default `40`)
- `SidekickSpeechMinDelay` (number, default `12`)
- `SidekickSpeechMaxDelay` (number, default `24`)

The player-facing left head is always Gene and the player-facing right head is
always Helix. This fixed mapping also determines which jaw moves for each card.

Facial tuning:

- `SidekickJawAngle` (number in degrees, default `13`)
- `SidekickLeftJawSign` / `SidekickRightJawSign` (`1` or `-1`)
- `SidekickBlinkTravel` (number in studs; automatically scales from model height)

Head tracking settings use the `HeadLook...` attributes documented at the top
of `SidekickHeadLook.client.luau`.
