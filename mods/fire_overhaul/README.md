# SierraBay Fire Overhaul

**ID модпака:** `FIRE_OVERHAUL`

**Work in progress.** This temporary English description summarizes the planned overhaul. Fire will spread across metal decks, consume oxygen and fuel, and damage structures under sustained heat. Smoke and heated ammunition will create additional hazards. Water, foam, and carbon dioxide will be available for suppression.

**Автор:** Aigamuxa.

### Stage 01. Baseline behavior

- `IgniteTurf()` creates a fire and registers it on the turf and in `SSturf_fire`. A repeated call increases the same fire's power up to 50. The current call does not return the fire object, so tests obtain it through the turf's `turf_fire`.
- On contact with a fire object, water subtracts the reagent volume from its power. The fire is removed when its power reaches zero or below. `water_act()` also has a separate probabilistic check based on the square of the depth.
- At power 20, each `process_waste()` call consumes 0.52 mol of oxygen, releases 0.39 mol of CO₂, and heats the air. Ordinary fire goes out when the oxygen supply falls below 0.5 mol. While an atmospheric hotspot is active, surface fire skips processing.
- Tests use temporary plating next to a turf tagged `space_turf`, return the turf to space, and verify that the turf reference and active-fire list are cleared after removal, water extinguishing, and burning out in vacuum.

**Stage verification.** `test/check-paths.sh` passed, and DreamChecker `suite-1.11` reported 0 diagnostics. The normal build and the test build on the `example` map both finished with `0 errors, 0 warnings`. DreamMaker separately reported `interface/skin.dmf: invalid file` in both builds.

Of 256 tests on the `example` map, 255 passed, including all four modpack tests, with 0 runtimes. The ZAS test involving a cargo shuttle was skipped because that shuttle is not on this map. The normal Sierra build was restored after the tests. Manual testing on Sierra is planned after the first simulation stage (checkpoints 01–04).

## Gameplay goals

An unattended fire should become a room-scale emergency. In SierraBay, metal can sustain combustion on inherited fuel, allowing fire to spread through an empty compartment without phoron or spilled fuel on every tile.

- A small fire is easy to extinguish and has limited spread.
- An established fire spreads across decks, ignites furnishings, and threatens occupants.
- A room fire produces heavy smoke, destroys equipment, and can set off ammunition.
- A sustained inferno can destroy barriers, breach the hull, and spread between decks.

Ordinary fires eventually burn out. Spilled fuel, combustible objects, ammunition stockpiles, and atmospheric combustion can sustain larger incidents. Use [the mechanical reference](../../.agents/Fire%20Mechanics/) as guidance for original DM behavior. All balance values are initial playtesting targets. Prioritize room-scale spread, effective firefighting, destructive sustained fires, and dangerous ammunition chain reactions when tuning them.

## Fire simulation

### Architecture and compatibility

Register the global modpack in `mods/global_modpacks.dm`. Keep new behavior in `mods/fire_overhaul/`, mirror overrides in `mods/_master_files/`, and document unavoidable core changes with Sierra tags.

| Component | Responsibility |
|---|---|
| `/obj/turf_fire` | Local fire state, including intensity and fuel |
| `SSturf_fire` | Resumable sweeps, active registrations, and deferred work |
| `/obj/hotspot` and ZAS | Atmospheric combustion, gas reactions, and pressure |
| Fire profiles and material properties | Growth, spread, suppression, flammability, fuel contribution, and heat resistance |
| Shared ignition and connectivity | Validate targets and routes, then create or replenish surface fires |
| Shared suppression | Apply each measured dose once |
| Thermal exposure | Track heating, cooling, and thresholds |
| Ammunition holders and cook-off queue | Discover, count, and consume live rounds, and execute validated bursts within rate limits |
| Fire smoke | Local density, movement, visibility, and inhalation |

Preserve `IgniteTurf()`, `AddPower()`, `fire_power`, `fire_act()`, and existing fire subtypes. Successful `IgniteTurf()` calls return the new or existing fire to support the psionic caller.

Process only active fires, smoke, and heated or cooling targets. Snapshot each sweep and honor `MC_TICK_CHECK`. Fires registered during a sweep join the next one. Skip deleted entries and commit deferred ignitions after the sweep. Use shared atmospheric connectivity checks for fire, liquid flashes, and smoke where applicable. Avoid world scans and repeated recursive inventory searches. Cache ammunition holders and invalidate stale references. Update lighting and icons on visual state changes and clean up registrations on deletion or turf replacement.

### Intensity and fuel

Track intensity and remaining fuel separately. Provide ordinary, incendiary, and permanent/admin profiles.

| Parameter | Initial value |
|---|---:|
| Simulation interval | 0.5 seconds |
| Intensity | 1–7 |
| Maximum fuel | 255 |
| Strong ignition fuel | 230 |
| Growth chance per interval | 55% |
| Minimum spreading intensity | 3 |
| Base spread chance | 60% |
| Child fuel inheritance | 80% |

Each interval follows this order.

1. Check environmental conditions and suppression.
2. Check neighboring combustible liquids for flash ignition.
3. Consume fuel equal to the current intensity.
4. Roll for intensity growth if fuel remains.
5. Attempt horizontal and vertical spread.
6. Apply scheduled heat, damage, and smoke effects.
7. If fuel is exhausted, reduce intensity by one and extinguish the fire at zero.

### Material flammability

Use the highest eligible flammability among the flooring and exposed objects. Metal surfaces use inherited fuel and contribute no additional fuel.

| Surface or material | Flammability | Additional fuel |
|---|---:|---|
| Paper and dry vegetation | 100% | High |
| Wood | 90% | High |
| Carpet and textiles | 85% | Medium |
| Plastics and rubber | 75% | Medium |
| Standard steel floor tiles | 60% | None |
| Bare metal plating | 45% | None |
| Reinforced flooring | 25% | None |
| Glass, stone, and ceramic | 0% | None |
| Space and submerged terrain | 0% | None |

### Ignition and propagation

Flamethrowers and incendiary weapons, burning liquid fuel, active atmospheric fires, serious explosions, ammunition cook-offs, cooking fires, and spreading fires can ignite clean metal. Integrate existing rockets and psionic ignition with the shared ignition procedure. Welding, ordinary sparks and gunfire, cigarettes, candles, and lighters cannot ignite clean metal. Routine heat can still ignite combustible gas and spilled fuel. Give serious explosions and cook-offs explicit ignition calls and preserve the behavior of ordinary `hotspot_expose()` callers.

For each eligible horizontal spread attempt, select one of the eight neighboring tiles uniformly. Calculate its ignition chance as `flammability × base spread chance / 100`. Standard steel has a 36% chance when selected. Skip blocked, submerged, protected, invalid, or already-burning targets. A failed attempt ends that interval's horizontal roll.

Check atmospheric edges in both directions for doors, windows, and other directional barriers. Diagonal spread requires at least one complete orthogonal route. Queue successful ignitions and revalidate them before applying them. Child fires start at intensity 1 and inherit 80% of the parent's pre-consumption fuel.

Make separate upward and downward attempts through genuine multiz openings. Fire may reach upper shaft rims or exposed lower decks. Reuse the horizontal queue and eligibility checks. Tiles that burn out naturally gain temporary resistance to reignition from spread.

A preliminary simplified simulation put strong fires at roughly six to seven tiles from the origin on unobstructed steel. Use that radius as a calibration target and validate it in SierraBay compartments with live atmospherics.

### Liquid fuel flashes

Check all eight neighbors for exposed `/obj/decal/cleanable/liquid_fuel` before ordinary spread. Eligible liquid ignites immediately even at low intensity. Each unit contributes 12 fuel, and every three units add one intensity level, subject to the simulation caps.

Coordinate with liquid handling in `hotspot_expose()`. Consume the liquid only after successful ignition, once per decal even when several fires compete for it.

### Atmospheric integration

Scale oxygen consumption, carbon dioxide production, and heat output by elapsed simulation time. Account for ZAS `group_multiplier` when evaluating local oxygen. Low oxygen weakens combustion, and ordinary fires go out in vacuum.

Surface fires can ignite combustible gas, and active hotspots can seed surface fires. Use one occupant-damage path when they overlap. Preserve existing tank, engine, phoron, and atmospheric gas-reaction calculations.

## Thermal exposure and destruction

### Shared exposure

Track actively heated and cooling targets. Record the strongest applicable exposure each interval so adjacent fires do not multiply heating. Let accumulated heat decay after suppression and keep permanent damage until repaired. Provide shared queries for objects, structures, and ammunition. Remove stale records on deletion or turf replacement.

### Objects and structures

Give paper, books, furniture, clothing, plants, plastics, fuel containers, and other suitable objects combustion properties. Objects heat up before ignition or destruction, and each consumed quantity contributes fuel once. Coordinate exposure with `fire_act()`, handle partial stacks, release surviving container contents, apply appropriate heat damage to machinery, and protect concealed underfloor objects until exposed.

| Target | Approximate failure time under continuous high heat |
|---|---:|
| Paper and light furnishings | 3–8 seconds |
| Wooden furniture | 10–15 seconds |
| Ordinary airlock | 20 seconds |
| Standard wall | 40 seconds |
| Emergency fire shutter | 60 seconds |
| Reinforced wall or hull | 75 seconds |
| Eligible exposed plating at maximum heat | 75 seconds |

Apply accumulated heat to airlocks, shutters, windows, walls, and reinforced walls. Structural failure requires intensity 5 or higher. Weaker fires accumulate heat more slowly and cannot destroy an intact barrier on their own. Accumulate enough damage before calling `damage_health()` with `DAMAGE_FIRE`. Respect resistances, minimum damage, braces, indestructibility, and area restrictions. Use native destruction and atmospheric updates so flames can cross after a barrier opens or fails.

Floors progress from scorching to broken tiles, exposed plating, and structural failure. Remove reinforcement before damaging underlying plating. Use native turf replacement and remove orphaned fires and exposure records after breaches. Decompression weakens combustion and can extinguish ordinary fires.

## Ammunition cook-offs

### Discovery and heating

Track live loose rounds, loaded magazines, ammunition boxes, chambered rounds, internal magazines, grenades, and explosive ordnance. Include worn and carried items and ammunition in ordinary nested storage such as backpacks and belts. Only explicitly fire-resistant storage shields its contents.

Deduplicate rounds referenced through multiple weapon and container fields. Magazines contain casing objects, while ammunition boxes store a count and type. Invalidate cached holders after movement, loading, unloading, or deletion. Exclude spent casings and empty holders.

Apply heat from surrounding fires and burning carriers. Accumulated heat decays as ammunition cools. Give increasingly urgent examination feedback, audible cracks and sizzling, and direct warnings to carriers. Cooling, extinguishing, or moving ammunition somewhere safe can prevent another burst once its heat falls below the threshold.

| Ammunition | Time at maximum heat | Fragment hazard | Fire contribution |
|---|---:|---|---|
| Loose cartridge | 8 seconds | Low | Small |
| Loaded pistol magazine | 10 seconds | Moderate | Medium |
| Loaded rifle magazine | 10 seconds | High | Medium |
| Shotgun ammunition | 10 seconds | High | Medium |
| Large ammunition box | 15 seconds | Severe | High |
| Incendiary ammunition | 6 seconds | Moderate | Very high |
| Grenades and explosive ordnance | 12 seconds | Native detonation | High |

Weaker fires take longer to reach these thresholds.

### Bursts and chain reactions

Replace random full-powered bullet discharges with localized flashes, reports, small blasts, and short-range embedding fragments. Use a dedicated helper with SierraBay's existing pellet and fragment projectiles. Each burst consumes a bounded batch of live rounds through its holder's API. Scale fragment output by ammunition type and quantity. Large boxes can burst repeatedly while rounds remain.

Concentrate injuries near the source and include each occupant on the source tile exactly once, even when the ammunition is deeply nested in a carrier's inventory. Respect armor, cover, and projectile collision. Ordinary bursts can severely injure nearby occupants and cause limited structural damage. Genuine ordnance uses native detonation.

Bursts can ignite eligible surfaces, replenish existing fires, and heat nearby ammunition. Log significant bursts and chains for administrative investigation. Use a resumable deferred queue with these rules.

- Allow one burst per holder per second and two ordinary bursts per tile per second.
- Preserve excess heat and pending work for later intervals.
- Revalidate location, protection, temperature, and live ammunition immediately before each burst.
- Defer chain reactions so a stockpile cannot trigger recursively in one processing call.

## Occupants, smoke, and firefighting

### Occupants and smoke

Crossing flames causes immediate intensity-dependent exposure with a repeat guard. Sustained exposure applies every two seconds, adding body heat and fire stacks. High fire stacks slow movement by up to 20%. Preserve clothing insulation, protected body parts, species behavior, Combat Extended armor heating, rolling, extinguishing, and normal fire-stack decay.

Add a dedicated fire-smoke subtype to the existing smoke system. Established fires generate smoke, with additional smoke from burning organic and synthetic materials. Smoke drifts through open atmospheric connections, rises through shafts, merges up to a density cap, and obscures visibility as density increases.

Sustained inhalation causes periodic coughing and oxygen loss. Respect gas masks, appropriate sealed internals, and synthetic physiology. Deduplicate movement-triggered and periodic exposure. Smoke dissipates after suppression, clears faster during decompression, and can linger briefly while the remains smoulder. Keep smoke local to the existing effect system.

### Suppression and equipment

| Method | Effect |
|---|---|
| Water | Cools the area, reduces intensity and fuel according to dose, and wets surfaces |
| Firefighting foam | Removes 2 intensity levels and 85% of remaining fuel per standard dose, and creates a temporary firebreak |
| CO₂ | Removes 4 intensity levels and 50% of remaining fuel per standard dose |
| Atmospheric venting | Removes oxygen and eventually extinguishes ordinary fire |
| Closed fire doors | Contain flames and smoke until opened or destroyed |

Scale effects by delivered reagent quantity and apply each dose once across turf and object callbacks. Wet surfaces absorb ignition attempts, submerged terrain is ineligible, and recently extinguished tiles gain temporary protection. Preserve hotspot cooling, personal extinguishing, and handheld and mech-mounted water extinguishers.

The plan assumes dedicated foam and CO₂ extinguishers, with final equipment preference pending. Provide refills and distribute the variants through firefighting equipment and engineering cargo. Supply fire-resistant ammunition cases and wearable pouches through security and cargo.

### Alarms and presentation

Connect established fires and dense smoke to functioning fire alarms and emergency shutters. Reuse SierraBay's sprites, lighting, smoke effects, and appropriate sounds.

Map the four existing fire stages to intensity. Add persistent scorch marks and soot, smouldering during burnout, and visible structural damage before failure. Give dangerously heated structures and equipment examination feedback and warning sounds. Give cook-off bursts distinctive flashes and fragmentation sounds. Group nearby fire sounds to limit repeated playback.

## Implementation roadmap

Develop all 25 checkpoints on one feature branch and release after integration and balancing. Each checkpoint should fit a separate commit and development session, build and run independently, and include deterministic tests for its new behavior. Use the design sections above for mechanics and balance values.

The postponed cases below have empty declarations in [unit_tests.dm](code/unit_tests.dm). The runner excludes them as templates. At each listed checkpoint, add the test body and remove its template marker.

### Milestone 1 — Simulation foundation

**01. Register the modpack and prepare tests.** Complete the skeleton and Russian metadata, record baseline ignition, extinguishing, and atmos behavior, and add the reusable fire test fixture. Verify both builds compile, example-map tests discover the mod, and creating and removing a fire leaves no registrations.

**02. Make `SSturf_fire` resumable.** Add snapshot processing and deferred ignition at the existing two-second interval. Interrupt a sweep and verify surviving original fires run once, new fires wait, and deleted or replaced entries are handled safely.

> **Postponed tests.** Implement `intensity_growth` and `fuel_consumption` at checkpoint 03.

**03. Add profiles, intensity, and fuel.** Preserve compatibility, enable half-second simulation with the existing sustained damage cadence, and map the visual stages. Leave autonomous spread disabled. Test caps, growth boundaries, consumption, burnout, refueling, repeated ignition, permanent fires, and existing callers.

**04. Add shared water suppression.** Compare direct water, handheld equipment, and mech extinguishers. Test wet and submerged surfaces, temporary reignition protection, and one suppression effect per delivered dose. Check existing hotspot and personal extinguishing.

### Milestone 2 — Atmospheric integration and propagation

**05. Integrate oxygen and hotspots.** Compare equivalent single-tile and grouped atmospheres across normal air, oxygen-poor air, vacuum, and combustible gas. Check that the shorter interval preserves consumption per unit time and overlapping hotspots apply occupant damage once.

**06. Add ignition sources and material eligibility.** Exercise each ignition category against steel, plating, reinforced floors, wood, glass, wet tiles, and submerged terrain. Check clean-metal restrictions and continued gas and liquid ignition from routine heat.

> **Postponed tests.** Implement `child_fuel_inheritance`, `material_spread_chance`, and `deferred_ignition_revalidation` at checkpoint 07.

**07. Enable horizontal spread.** Force all eight directions and probability boundaries. Verify steel's conditional chance, pre-consumption fuel inheritance, closed doors, directional windows, sealed corners, reignition resistance, and the absence of same-sweep cascades. Manually compare a strong ignition in empty steel with a small ignition on bare plating, including spread and burnout.

**08. Add liquid flashes.** Ignite a fuel trail with low-intensity fire. Test competing sources, wet fuel tiles, blocked routes, and preservation of the decal after a failed ignition.

**09. Enable vertical spread.** Test shafts, sealed floors, blocked rims, disconnected decks, and concurrent horizontal and vertical attempts.

### Milestone 3 — Thermal exposure and destruction

> **Postponed test.** Implement `thermal_accumulation_and_cooling` at checkpoint 10.

**10. Add reusable thermal tracking.** Leave destructive effects disabled. Compare one source with four adjacent sources and test intermittent exposure, cooling, threshold crossing, deletion, and turf replacement.

**11. Enable object combustion.** Burn individual objects, partial stacks, and nested containers. Verify finite fuel, target destruction times, surviving contents, machinery heat damage, and protection of concealed objects.

**12. Enable structural damage.** Hold controlled maximum heat against each barrier and check the failure targets. Verify closed barriers contain fire until opening or failure, ordinary fires leave reinforced hull intact, and cooling preserves existing damage.

**13. Enable floor degradation and breaches.** Verify damage ordering, protected and reinforced floors, a breach under continuously fueled maximum heat, cleanup after turf replacement, and extinction through decompression.

### Milestone 4 — Occupants and smoke

**14. Integrate occupant fire exposure.** Compare stationary and moving occupants, repeated crossings, overlapping hotspots, clothing protection, species, and extinguished occupants. Verify the sustained cadence and movement penalty cap.

> **Postponed test.** Implement `smoke_density` at checkpoint 15.

**15. Add fire-smoke generation and movement.** Test density and visibility, closed-door containment, movement through an open shaft, source removal, decompression clearing, and cleanup. Confirm unrelated smoke retains its behavior.

> **Postponed test.** Implement `smoke_inhalation` at checkpoint 16.

**16. Add inhalation.** Compare protected and unprotected occupants at different densities. Verify effects stop after leaving smoke and repeated crossings cannot multiply them.

### Milestone 5 — Ammunition cook-offs

**17. Discover and track ammunition holders.** Add shielding and ownership tracking before heating or consumption. Test exact live counts before and after transfers in nested inventories with loaded weapons, magazines, boxes, loose rounds, and spent casings.

**18. Add heating and warnings.** Advance exposure to each category threshold and mark holders ready for future bursts. Test audible, examination, and carrier warnings, cooling after relocation, shielding, and removal of empty holders.

> **Postponed tests.** Implement `cookoff_round_consumption` and `cookoff_burst_limits` at checkpoint 19.

**19. Add deferred consumption.** Use harmless test effects for queued bursts. Test exact consumption, rate limits, fairness, cancellation after cooling, valid gun state, and absence of recursion.

**20. Add localized fragmentation.** Use a controlled arena with a carrier, adjacent targets, armor, and barriers. Check source-tile exposure, embedding, bounded range, physical obstruction, and limited structural damage.

**21. Enable secondary ignition and chain reactions.** Test a burning ammunition locker and a loaded soldier's inventory. Verify staggered bursts, severe nearby shrapnel injuries, secondary fires, native ordnance detonation, logging, interruption by cooling, and bounded processing under simultaneous fire and explosion loads.

### Milestone 6 — Countermeasures and presentation

> **Postponed tests.** Implement `foam_dose` and `carbon_dioxide_dose` at checkpoint 22.

**22. Add foam and CO₂ extinguishers.** Compare equal measured doses across all three agents. Test partial doses, extinction, foam firebreaks, refills, and water equipment compatibility.

**23. Add fire-resistant ammunition storage and finish supply integration.** Compare ordinary and protected storage through nesting, equipment changes, transfers, and container destruction. Confirm security and cargo orders supply usable items.

**24. Finish alarms, effects, and audio.** Run a compartment fire with functioning, disabled, and unpowered alarms. Verify shutter containment, reopening and failure, alarm recovery, visible damage, and bounded sound frequency.

### Milestone 7 — Integration and balancing

**25. Run full scenarios, profile, and tune.** Complete these passes in order.

| Pass | Work |
|---|---|
| 25A — Propagation | Repeat steel, plating, reinforced flooring, and fueled-fire simulations. Record spread radius, affected tile count, lifetime, and oxygen consumption. |
| 25B — Gameplay | Test Sierra corridors, engineering, cargo, the armory, occupied rooms, multiz shafts, and exterior hull. Tune destruction, smoke, suppression, and ammunition hazards. |
| 25C — Performance | Profile increasing counts of fires, smoke tiles, heated structures, and ammunition holders. Check subsystem budget, queue completion, registration cleanup, and recovery after extinction. |

Use repeated trials for probabilistic balance and deterministic tests for mechanical invariants. Judge the result by room-scale spread, natural burnout, and effective firefighting. Before release, "rewrite README to actually contain description" by replacing the roadmap with a description of the implemented mod in Russian. Include final balance values and actual overrides, defines, assets, and tagged core changes. Replace the temporary English modpack description with the final Russian text.

## Verification

Use `/datum/unit_test` and the example-map framework. Exercise production procedures in temporary arenas and restore modified turfs during cleanup. Advance simulation intervals directly and control random rolls for repeatable growth and spread tests. Assert cleanup using counts of active fires, smoke, heated targets, and pending queue entries.

At each checkpoint, follow the repository's Windows verification workflow in order.

1. Add deterministic tests for the new behavior.
2. Run repository path checks and DreamChecker `suite-1.11`.
3. Compile the normal project and check the final tally for zero errors and warnings.
4. Compile the example-map unit-test project and check its final tally for zero errors and warnings.
5. Run DreamDaemon and wait for the new round log's final test verdict and runtime count.
6. Restore the normal build before manual Sierra testing.
7. Record results, skipped checks, outstanding issues, and separate diagnostics such as `interface/skin.dmf: invalid file` before committing.

At each milestone, rerun the accumulated regression suite and manually verify the mechanic in play. Check cleanup after extinguishing, deletion, and turf replacement. Compare subsystem processing to the previous milestone and fix regressions before adding dependent mechanics.
