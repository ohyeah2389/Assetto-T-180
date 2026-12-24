# v0.1.0 - 2024/12/2

Initial public release
Electric drivetrain and regenerative braking

# v0.2.0 - 2024/12/3

Added:
- Mechanical AWD drivetrain
- Mechanical friction brakes
- Auto shift points in `ai.ini`
- Setup options for gearing
- Setup options for differentials
- "Megacharger" with boost button
- Flame effects
- FFB damping 
- Custom soundbank

Changed:
- Aero center of pressure
- Decreased handbrake torque
- Corrected driver steering animation range
- Altered shift timing and other shifting-related parameters
- Increased clutch max torque
- Wheel steering controller tuning
- Updated `ui_car.json`

Removed:
- Anti-lock brake assist
- Electric drivetrain

# v0.2.1 - 2024/12/6

Added:
- Jump jacks
- Control to remove rear wheel steering
- Control to modify rear wheel steering
- Throttle-off sounds

Changed:
- Car model additions, including steering wheel
- Steering animations
- Box and mesh colliders
- Mirror position and mesh pointer
- Increased handbrake torque
- Increased afterburner fuel amount from 20s to 1000s
- Extra switch help info
- Misc soundbank tweaks
- UI preview image

# v0.3.0 - 2025/1/4

Added:
- Differential preloads
- Headlights
- Flame effects for fuel injection and thruster

Changed:
- Aero balance
- F6 cameras
- Driver camera position
- Colliders
- Jump jack logic
- Fixed PID calculations
- Improved steering logic
- Adjusted suspension spring rates and bumpstop parameters
- Adjusted tire model parameters
- Updated `ui_car.json`

# v0.4.0 - 2025/1/6

Added:
- Additional gear ratio options

Changed:
- Increased max brake torque
- Rebuilt steering linkage system ("T-360 mechanism")
- Retuned steering controller for new linkage system
- Increased crab angle power in steering controller
- Switched to Extended Controls for controls binding
- Unified thruster and afterburner code into single turbojet module
- Fixed bugs in jump jack system (controls, positioning)
- Physics kernel module update (rotary mode now supports exponential friction)
- Updated `ui_car.json`
- Aero balance
- 

Removed:
- Irrelevant setup items

# v0.4.1 - 2025/1/6

Changed:
- Fixed missing steering modes in Extended Controls

# v0.5.0 - 2025/1/11

Added:
- FFB effects
- Front steer lock control
- Manual spin override
- PID module protections
- 0 RPM minimum clamp for turbine module

Changed:
- Steering controller tweaks and better mode support
- Use coilovers for suspension instead of discreet spring and damper beams
- Stiffened anti-roll bars
- Increased tire vertical damping rate slightly
- Recolored and rebalanced flame effects

# v0.6.0 - 2025/2/16

Initial open-source release

Added:
- Corsair vehicle
- Mach 6 vehicle
- FFB tuning options
- Steering computer tuning options

> Additional changes were made beyond these for this update, but were not recorded properly

# v0.7.0 - 2025/2/20

- Added custom sounds for the Corsair
- Lowered Corsair's max RPM and retuned torque and gearing to compensate
- Took another pass at the Mach 6 sounds
- Headlights and brakelights on the Mach 6
- Initial steering wheel model on the Mach 6
- Blue flames on the Mach 6
- Added approximation for turbine effects in replay
- Generation 2 steering controller
- Fixed tires overheating at very high speeds
- Some level of suspension tuning to help prevent bottoming out in loops
- Raised collision hull bottom to help prevent bottoming out in loops
- F6 cameras for the Mach 6

# v0.8.0 - 2025/3/26

- Added Fumée
- Added twin turbine system for Fumée
- Added custom drivetrain/differential system for unconventional cars (Fumée)
- Slightly increased suspension raise height at 200kmh
- Added throttle bias to final front wheel steering stage
- Widened spring preload setup range
- Softened suspension and removed base preload
- Removed requirement for clutch and activated autoclutch in anticipation of clutch pedal reuse
- Tuned and smoothed low-speed/stationary steering
- Removed deprecated crab and spin modes
- Switched replay turbine estimation to a throttle-based one to support the twin turbine system (replay estimations still WIP)

# v0.9.0 - 2025/4/26

- Added Talon
- Added aero fin to Fumée
- Slightly increased inertiabox for all cars
- Separated front and rear clutch exponent on Fumeé for more rear torque in part throttle
- Removed torque transfer between turbojet and piston engine
- Removed turbojet clutch disconnect control
- Added setup option for torque split
- Added setup option for rear horizontal stabilizer angle (changes chassis stable angle of attack during flight)
- Reduced engine and turbine volume
- Decreased Corsair power by 20%
- Deleted spurious old turbothruster script
- Decreased turbine start and end assist angles from 30-90 to 20-60
- Added option for twin turbojets (for Talon)
- Fixed oversight with internal rotary physics inertia calculations, retuned physics appropriately
- Updated replay logic to be closer to the individual cars' implementations

# v0.9.1 - 2025/5/13

- Removed deprecated spin mode turbine zeroing
- Added fuel pump state check for afterburner thrust generation
- Added wheel repair lockout line

# v0.10.0 - 2025/5/29

- Lockout CSP version to v0.2.9public
- Added Racer X's Augury
- Reworked and extended tire life
- Retuned Mach 6's engine for lower redline
- New sound for the Mach 6, shared with Augury
- Bound clutch to turbine throttle, forced on autoclutch
- Changed Fumée power system: removed FADEC override, re-added afterburner, changed gear ratios
- Set names and icons for all skins, added skin texture names for Fumée/Type A and Mach 6
- Added data.acd packing support, packed data.acds for all built cars
- Compilation date message now double-line-broken
- Fixed high suspension level above 400kmh
- Re-added flames to turboshaft cars
- Updated Fumée and Type A afterburner graphics, backfire flames position
- Added internal performance/balancing tracker (not used yet, can be viewed in Lua Debug app)
- Swapped modern driver for 60's driver model
- Small aero balance tweaks
- Added damper tuning (partial due to unresolved bug)
- Decreased collider height for compatibility with custom physics tracks
- Deactivated TORQUE_MODE_EX
- Added brake light off color for Mach 6
- Added turbine glow for Mach 6

# v0.10.1 - 2025/6/7

- Changed Augury weight to regulation 850kg
- Increased brake torque for all cars from 5000Nm to 5500Nm
- Increase clutch max torque from 2000Nm to 2500Nm to prevent slipping on gear changes
- Detuned Fumée
- Fixed torque calculation bug on Fumée's drivetrain
- Edited build process so that car folders are under the content/cars/car_folder hierarchy
- Raised collider to pre-v0.10 position (0.2m from 0.1m)
- Deactivate T-180 specific steering code if car is configured as a traditionally steered car
- Added support for defining thrust application point
- Removed damper config options (temporary)
- Removed all sparks (temporary)
- Fixed front diff config typo
- Changed Fumée burner color to standard blue

# v0.11.0 - 2025/9/24

- Added GRX
- Added Matryoshka
- Added Hangul
- Added Gladiator
- Added turbo inline 6 soundbank for use on the Hangul and future cars
- Slightly shrunk the Talon's inertiabox on the lateral and longitudinal axes
- Added support for thrust vector pitch angle, implemented for the GRX as it has upwards-firing thrusters
- Updated Augury's default skin's name from "Racer X" to "Augury"
- Added replay tracking for numerous graphics-linked script controller channels
- Increased clutch maximum torque by 500 Nm for Augury, Corsair, Mach 6, Type A to prevent slippage
- Added driver helmets created by Kamen-Ramen for Speed Racer, Kellie Kalinkov, Rex Racer, Jack Taylor, Skull Duggery, and Taejo Togokahn
- Extended flames system to support arbitrary amounts of coordinates for Hangul, GRX, Matryoshka, and more in the future
- Continued art pass for Mach 6 with new, higher detail default skin
- Hand-unwrapped UV maps for the Mach 6 and Fumée/Type A
- Added new Mach 6 soundbank (also used on the Augury)
- Decreased Fumée/Type A's vertical fin's chord length for performance balance (Fumée may be underpowered again due to this)
- Removed handbrake torque
- Tilted center fixed body aero element from -6 to -4 deg to eliminate its role in downforce production
- Set default horizontal stabilizer angle to 6deg from 12deg to somewhat compensate for changed flight characteristics, though many tracks will need a different value anyway
- Added a custom yaw-agnostic, ride-height sensing downforce production system (similar to a McMurtry Spéirling or Chaparral 2J, but linearly increasing with speed and not producing downforce while stationary)
- Added "Corner Control", bound to the clutch pedal, to assist in quick corners (read above for description and usage tips), with corresponding setup items for customization
- Changed turbojet clutch curve for better use with Corner Control
- Tuned rebound damping (thanks for the tips, carnerd1230!)
- Fixed autoshift points for Demo Car
- Tuned Protocar tires: decreased overall grip level, changed falloff curve, decreased heat production due to friction, decreased rolling resistance addition due to slip
- Continued Fumée cockpit art pass with more detail, a custom steering wheel, and mirrors
- Removed some unused, uncalled, vestigial scripts
- Added limiting option to the servo angle to prevent the wheels from steering too far if desired (providing optional behavior similar to before the T360 twin-piston steering geometry was added)
- Added option to disable the potentially unwanted inversion assist, which might help with the wheels getting stuck facing backwards after spins
- Fixed a bug that was causing a super-strong FFB centering force (I may need to add this back in a configurable manner in a future update)
- Clarified license included with the release (art assets are and have always been BY-NC-ND, physics assets are and have always been BY-NC-SA)

# v0.12.0 - 2025/12/24

- Added Gigerbon/Type E
- Added Type F (Gödelian)
- Added heating system to turbojet to combat turbine overuse
- Added "OneEightyDash" companion app showing heat values and some wheel data
- Lowered overall downforce level
- Reintroduced downforce falloff with increasing drift angle, but it doesn't entirely disappear
- Blend piston engine throttle into turbojet throttle, spooling up turbojet somewhat with throttle pedal
- Simplified turbojet simulation now accounts for vehicle speed (higher thrust with higher speed, up to Mach effect ranges)
- Extended tire life significantly after initial dropoff
- Added separate front/rear jump jack controls
- Restored flame offset correction from v0.10.0
- Boosted Gladiator torque at lower RPMs as compared to base V12 curve
- Fixed broken shift points on Hangul
- Updated Krysha, GRX, Hangul skins, added proper Togokahn Motors skin for Hangul (thanks FL_2646!)
- Zero wheel target angle when that wheel leaves the ground (improves flight stability)
- Fixed more drivetrain.ini typos
- Adjusted flame color for Augury, Hangul, Krysha
- Rewrote parts of the graphics controller script for maintainability, modularity
- Entirely removed vestigial turbojet fuel system
- Started work on performance tracker system for better BOP analysis in future
- Slightly modified many car's turbojet physics, power parameters
- Renamed "Turbojet Throttle Override" to "Turbojet Afterburner" because that's easier to understand
- Damage controller channel repurposed to output turbojet heat
- Added visual heat glow for most car's turbojet engines
- Updated to latest 1D physics module version
- Moved default brake bias forwards 2%
- Updated description text for many cars, fixed typos, semantics
- Moved Fumée/Type A default cockpit viewpoint forward 10cm
- Updated description power/torque values and curves for many cars
- Removed flame visuals from GRX
- Fixed autolift/autoblip timing
- Removed more unused/vestigial physics and graphics files
- Set a defined fuel efficiency value, slightly more fuel efficient than the default
- Renamed Gladiator to Lightning in UI

# v0.13.0 - 2026/12/24

## New Vehicles
- Sports-125
- Type R (Protocar)

## Physics Config
- Decrease and rebalance engine torque curve across all cars
- Added suspension setup options: damper rates, spring rates, ARB rates, bumpstop rates, bumpstop gaps
- Reworked Protocar tire load sensitivity curves by `Quantum racer aka Carnerd`
- Rebuilt Protocar suspension kinematics, rates, steering geo by `Quantum racer aka Carnerd`
- Increase handbrake torque for Protocars from 2500 to 15500
- Remove second turbo from Protocars (excluding Mach 4), decrease strength of single remaining turbo by 15% for engine power balance
- Recalibrate stock final drive across all cars
- Hash setup item indices based on their IDs
- Use IDs for setup items instead of their indices
- Store turbojet temperatures in replay data

## Physics Code
- Experimental CPU opponent control/physics model
- Rebalance car-specific thrust multipliers across all cars
- Increased turbojet regular thrust multiplier from 1.5x to 3x
- Increased turbojet afterburner thrust from 2.5kN to 6kN
- Cut turbojet thrust when not drifting by up to 40%, restoring thrust as drift angle increases
- Cut turbojet main throttle when in the air to decrease pitch down moment
- Balance adjustments to turbojet heat generation:
    - Less core heating from normal and afterburner thrust 
    - Less frame heating from afterburner thrust 
    - Higher core and frame cooling with airspeed
- Decreased base synthetic downforce coefficient for T-180s from 200 to 150
- Removed synthetic downforce dropoff with increasing drift angle
- Add "stalling" effect to synthetic downforce application when car is under high vertical G load (may help to combat loop clipping)
- Add roll control on steering axis while in the air
- Steering control: added support for multiple controller models
- Steering control: added Modern controller model (easier to drive normally, harder to do tricks with)
- Steering control: added Active controller model by `roun12` (easier to drive on controller, easier to do tricks with)
- Fully deactivate turbojet in pits/menu
- Changed suspension height control system from springrate stiffening to spring perch displacement
- Add setup option for disabling turbojet throttle-up on corner pedal depression
- Add setup option for changing afterburner level on corner pedal depression
- Add export of custom data channels for the app [Telemetrick](https://www.overtake.gg/downloads/assetto-corsa-telemetrick.73265/)
- Tuned corner pedal curve to turbojet throttle/afterburner
- Removed forced awakened physics
- Removed brake auto hold mechanism
- Performance optimizations
- Load steering controller code only when needed
- Jump jacks: fixed some math errors in force generation, especially surrounding shoe-ground interactions
- Jump jacks: expose spring and friction settings
- Jump jacks: added debug drawing support
- Improved safety of setup value handling
- Fix wrong access point/data update rate for some data fields
- Fade in reset steering angle command when car is reset to pits to combat the car flinging off into space
- Drive suspension height control system from Lua instead of controller INIs
- Added soft endstops mode to physics module
- Add v2 PID module, update some modules to use it (`ActiveSusp`, `FADEC`, `Turbojet`)
- Add gamepad axis polling code by `roun12`, with some improvements
- Add debug gating to stop displaying Lua Debug values for non-debug cars, saving performance

## Graphics Config
- Add baked vertex ambient occlusion across all cars
- Correct values for CSP TyresFX
- Add option for car-specific base extension configs

## Graphics Code
- Replace turbojet particle-based flame effect with custom shader-based effect across all cars
- Performance optimizations
- Add custom shader-based supersonic vapor cone effect
- Limit graphics script to only run on the nearest 4 cars to the camera
- Implement experimental online turbine data syncing
- Ensure material uniqueness for turbine glow meshes
- Added support for per-car display code
- Add rendering camera for Lua mirror displays

## Audio
- Rebalance external engine audio levels back down to -16 LUFS
- Rebalance internal engine audio levels back down to -14 LUFS
- Switch back to stock internal/external engine events

## OneEightyDash
- Make app window movable

## Car-Specific Changes
- Augury: new skins (black, proto)
- Corsair: add car-specific extension config for nePBR materials
- Corsair: fix autoshift points
- GRX: updated skins
- Mach 4: reworked model and UV maps
- Mach 4: reworked textures (thanks to `MTBCooler` for the textures rework)
- Mach 4: added Lua cockpit displays
- Mach 6: added Lua cockpit displays
- Mach 6: added model details to cockpit (thanks to `ZORG Sinister` for the source model work)
- Mach 6: implemented suspension animations
- Mach 6: minor model corrections
- Mach 6: move skin-specific extension config data to car-specific extension config file
- Matryoshka: updated main skin, removed Infernal Oil skin (outdated for new UV maps)
- Matryoshka: updated model and UV maps (thanks to `Mad Agus` for the model rework)
- Type A/Fumée: decreased physical size of car
- Type A/Fumée: reworked and improved model (thanks to `Mad Agus` for the model rework)
- Type E: updated skins, added extension configs for skins
- Type F: updated skins
- Uniron: minor model rework (thanks to `Mad Agus` for the model rework)
- Uniron: slightly decreased physical size of car
- Uniron: updated skins
