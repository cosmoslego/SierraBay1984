/datum/unit_test/fire_overhaul_registration
	name = "Fire Overhaul - Modpack registration"

/datum/unit_test/fire_overhaul_registration/start_test()
	var/singleton/modpack/fire_overhaul/manifest = GET_SINGLETON(/singleton/modpack/fire_overhaul)
	if(SSmodpacks.loaded_modpacks[manifest.name] == manifest)
		pass("Fire Overhaul is registered by SSmodpacks.")
	else
		fail("Fire Overhaul is missing from the loaded modpacks.")
	return TRUE

/datum/unit_test/fire_overhaul
	name = "Fire Overhaul - Template"
	template = /datum/unit_test/fire_overhaul
	var/turf/simulated/floor/test_floor
	var/active_fire_count
	var/list/additional_floors = list()

/datum/unit_test/fire_overhaul/start_test()
	if(!prepare_fire_floor())
		fail("No empty space tile beside the test landmark could host a temporary fire floor.")
		return TRUE

	active_fire_count = length(SSturf_fire.fires)
	var/problem = run_fire_test()
	restore_fire_floor()

	if(problem)
		fail(problem)
	else if(length(SSturf_fire.fires) != active_fire_count)
		fail("The test left a fire registered with SSturf_fire.")
	else
		pass("Fire behavior and registration cleanup matched expectations.")
	return TRUE

/datum/unit_test/fire_overhaul/Destroy()
	restore_fire_floor()
	return ..()

/datum/unit_test/fire_overhaul/proc/prepare_fire_floor()
	var/turf/landmark = get_space_turf()
	if(!landmark)
		return FALSE

	for(var/direction in GLOB.cardinal)
		var/turf/candidate = get_step(landmark, direction)
		if(can_prepare_fire_floor(candidate))
			test_floor = candidate.ChangeTurf(/turf/simulated/floor/plating)
			return TRUE
	return FALSE

/datum/unit_test/fire_overhaul/proc/can_prepare_fire_floor(turf/candidate)
	if(candidate?.type != /turf/space || length(candidate.contents))
		return FALSE
	var/turf/below = GetBelow(candidate)
	return !below || isspaceturf(below)

/datum/unit_test/fire_overhaul/proc/add_fire_floor(turf/candidate)
	RETURN_TYPE(/turf/simulated/floor)
	if(!can_prepare_fire_floor(candidate))
		return
	var/turf/simulated/floor/floor = candidate.ChangeTurf(/turf/simulated/floor/plating)
	additional_floors += floor
	return floor

/datum/unit_test/fire_overhaul/proc/restore_fire_floor()
	for(var/turf/simulated/floor/floor as anything in additional_floors)
		QDEL_NULL(floor.turf_fire)
		floor.ChangeTurf(/turf/space)
	additional_floors.Cut()

	if(!test_floor)
		return

	test_floor.flooded = FALSE
	QDEL_NULL(test_floor.turf_fire)
	test_floor.ChangeTurf(/turf/space)
	test_floor = null

/datum/unit_test/fire_overhaul/proc/run_fire_test()
	return "The test must implement run_fire_test()."

/datum/unit_test/fire_overhaul/proc/is_fire_removed(obj/turf_fire/fire)
	return QDELETED(fire) && !test_floor.turf_fire && !(fire in SSturf_fire.fires) && length(SSturf_fire.fires) == active_fire_count

/datum/unit_test/fire_overhaul/proc/set_test_oxygen(turf/simulated/floor/floor, local_oxygen, group_size = 1)
	RETURN_TYPE(/datum/gas_mixture)
	var/datum/gas_mixture/air = floor.return_air()
	air.gas.Cut()
	air.temperature = T20C
	air.group_multiplier = group_size
	air.adjust_gas(GAS_OXYGEN, local_oxygen * group_size)
	air.update_values()
	return air

/datum/unit_test/fire_overhaul/proc/apply_test_water(atom/target, dose)
	var/datum/reagents/water = new(dose, test_floor)
	water.add_reagent(/datum/reagent/water, dose, safety = TRUE)
	if(isturf(target))
		water.touch_turf(target)
	else
		water.touch_obj(target)
	qdel(water)

/datum/unit_test/fire_overhaul/ignition
	name = "Fire Overhaul - Ignition and deletion baseline"

/datum/unit_test/fire_overhaul/ignition/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire) || fire.loc != test_floor || fire.fire_power != 20 || !(fire in SSturf_fire.fires))
		return "IgniteTurf did not create and register a fire with the requested power."

	test_floor.IgniteTurf(15)
	if(test_floor.turf_fire != fire || fire.fire_power != 35 || length(SSturf_fire.fires) != active_fire_count + 1)
		return "Reigniting the tile did not add power to its single registered fire."

	test_floor.IgniteTurf(30)
	if(fire.fire_power != 50)
		return "Repeated ignition did not respect the 50 power cap."

	qdel(fire)
	if(!is_fire_removed(fire))
		return "Deleting a fire left a turf reference or an active registration."

/datum/unit_test/fire_overhaul/water
	name = "Fire Overhaul - Water extinguishing baseline"

/datum/unit_test/fire_overhaul/water/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire))
		return "The fire for the water test could not be lit."

	var/datum/reagents/water = new(20, test_floor)
	water.add_reagent(/datum/reagent/water, 5, safety = TRUE)
	water.touch_obj(fire)
	var/reduced_power = !QDELETED(fire) && fire.fire_power == 15
	water.add_reagent(/datum/reagent/water, 10, safety = TRUE)
	water.touch_obj(fire)
	qdel(water)

	if(!reduced_power)
		return "Five units of water did not reduce fire power by five."
	if(!is_fire_removed(fire))
		return "Water equal to the remaining power did not remove the fire and its registrations."

/datum/unit_test/fire_overhaul/atmosphere
	name = "Fire Overhaul - Atmospheric combustion baseline"

/datum/unit_test/fire_overhaul/atmosphere/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire))
		return "The fire for the atmospheric test could not be lit."

	var/datum/gas_mixture/air = test_floor.return_air()
	air.gas.Cut()
	air.temperature = T20C
	air.adjust_gas(GAS_OXYGEN, 20)

	if(!fire.process_waste())
		return "The fire did not burn in oxygen."
	if(abs(air.get_gas(GAS_OXYGEN) - 19.48) > 0.001 || abs(air.get_gas(GAS_CO2) - 0.39) > 0.001 || air.temperature <= T20C)
		return "The fire did not consume 0.52 mol of oxygen, release 0.39 mol of CO2, and heat the air."

	air.gas.Cut()
	air.update_values()
	fire.Process()
	if(!is_fire_removed(fire))
		return "Processing the fire in vacuum did not extinguish it and clear its registrations."

// Ignition and registration.
/datum/unit_test/fire_overhaul/ignition_returns_fire
	name = "Fire Overhaul - Ignition returns the registered fire"

/datum/unit_test/fire_overhaul/ignition_returns_fire/run_fire_test()
	var/obj/turf_fire/fire = test_floor.IgniteTurf(20)
	if(QDELETED(fire) || fire != test_floor.turf_fire || !(fire in SSturf_fire.fires))
		return "IgniteTurf did not return the new registered fire."

/datum/unit_test/fire_overhaul/reignition_returns_fire
	name = "Fire Overhaul - Reignition returns the existing fire"

/datum/unit_test/fire_overhaul/reignition_returns_fire/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/original = test_floor.turf_fire
	if(QDELETED(original))
		return "Could not light the original fire."

	var/obj/turf_fire/reignited = test_floor.IgniteTurf(15)
	if(reignited != original || test_floor.turf_fire != original || length(SSturf_fire.fires) != active_fire_count + 1)
		return "Reignition did not return the same single registered fire."

/datum/unit_test/fire_overhaul/initial_power_cap
	name = "Fire Overhaul - Initial fire power cap"

/datum/unit_test/fire_overhaul/initial_power_cap/run_fire_test()
	test_floor.IgniteTurf(60)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire) || fire.fire_power != 50)
		return "Initial ignition above the legacy power cap did not create a fire at power 50."

/datum/unit_test/fire_overhaul/duplicate_fire_registration
	name = "Fire Overhaul - Duplicate construction preserves fire registration"

/datum/unit_test/fire_overhaul/duplicate_fire_registration/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/original = test_floor.turf_fire
	if(QDELETED(original))
		return "Could not light the original fire."

	var/obj/turf_fire/duplicate = new /obj/turf_fire/small(test_floor)
	var/registration_intact = QDELETED(duplicate) && test_floor.turf_fire == original && (original in SSturf_fire.fires)
	registration_intact = registration_intact && length(SSturf_fire.fires) == active_fire_count + 1
	if(!QDELETED(duplicate))
		qdel(duplicate)
	// The turf reference can be lost while the original remains registered.
	qdel(original)
	if(!registration_intact)
		return "Rejecting a duplicate fire corrupted the original fire registration."

/datum/unit_test/fire_overhaul/turf_replacement
	template = /datum/unit_test/fire_overhaul/turf_replacement
	var/replacement_type

/datum/unit_test/fire_overhaul/turf_replacement/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire))
		return "Could not light the fire before replacing the turf."

	var/turf/replacement = test_floor.ChangeTurf(replacement_type)
	var/clean_replacement = replacement?.type == replacement_type && !replacement.turf_fire
	clean_replacement = clean_replacement && QDELETED(fire) && !(fire in SSturf_fire.fires)
	if(!QDELETED(fire))
		qdel(fire)
	if(replacement && replacement.type != /turf/space)
		replacement.ChangeTurf(/turf/space)
	test_floor = null
	if(!clean_replacement)
		return "Replacing burning plating with [replacement_type] left a fire or a registration."

/datum/unit_test/fire_overhaul/turf_replacement/space
	name = "Fire Overhaul - Replacing burning plating with space"
	replacement_type = /turf/space

/datum/unit_test/fire_overhaul/turf_replacement/wall
	name = "Fire Overhaul - Replacing burning plating with a wall"
	replacement_type = /turf/simulated/wall

// Checkpoint 02.
/obj/turf_fire/fire_overhaul_test_counter
	var/process_calls = 0
	var/pause_after_processing = FALSE

/obj/turf_fire/fire_overhaul_test_counter/Process()
	process_calls++
	if(pause_after_processing)
		pause_after_processing = FALSE
		SSturf_fire.pause()

/datum/unit_test/fire_overhaul/sweep
	template = /datum/unit_test/fire_overhaul/sweep
	var/register_during_pause = FALSE

/datum/unit_test/fire_overhaul/sweep/run_fire_test()
	for(var/direction in GLOB.alldirs)
		add_fire_floor(get_step(test_floor, direction))
		if(length(additional_floors) == 2)
			break
	if(length(additional_floors) < 2)
		return "Could not prepare three temporary floors for the fire sweep."

	var/original_state = SSturf_fire.state
	var/original_tick_limit = Master.current_ticklimit
	var/list/original_fires = SSturf_fire.fires
	// Run only the test fires and pause after the first callback.
	SSturf_fire.fires = list()
	Master.current_ticklimit = TICK_USAGE + 100
	var/problem = check_sweep()
	SSturf_fire.state = original_state
	Master.current_ticklimit = original_tick_limit
	SSturf_fire.fires = original_fires
	return problem

/datum/unit_test/fire_overhaul/sweep/proc/check_sweep()
	var/obj/turf_fire/fire_overhaul_test_counter/first = new(test_floor)
	var/obj/turf_fire/fire_overhaul_test_counter/second = new(additional_floors[1])
	first.pause_after_processing = TRUE
	var/datum/controller/subsystem/subsystem = SSturf_fire
	subsystem.state = SS_RUNNING
	subsystem.fire(FALSE)
	var/paused_after_first = subsystem.state == SS_PAUSED && first.process_calls == 1 && !second.process_calls

	var/obj/turf_fire/fire_overhaul_test_counter/new_fire
	if(register_during_pause)
		new_fire = new(additional_floors[2])
	subsystem.state = SS_RUNNING
	subsystem.fire(TRUE)
	var/originals_ran_once = first.process_calls == 1 && second.process_calls == 1
	var/new_fire_waited = !new_fire || !new_fire.process_calls

	subsystem.state = SS_RUNNING
	subsystem.fire(FALSE)
	var/new_fire_ran_next_sweep = !new_fire || new_fire.process_calls == 1
	qdel(first)
	qdel(second)
	if(new_fire)
		qdel(new_fire)

	if(!paused_after_first)
		return "The sweep did not pause after processing the first fire."
	if(!new_fire_waited || !new_fire_ran_next_sweep)
		return "A fire registered during a pause should run first in the next sweep."
	if(!originals_ran_once)
		return "Resuming the sweep did not process each original fire exactly once."

/datum/unit_test/fire_overhaul/sweep/resumed_sweep
	name = "Fire Overhaul - Resuming a sweep processes each fire once"

/datum/unit_test/fire_overhaul/sweep/resumed_sweep_new_fire
	name = "Fire Overhaul - A fire registered during a pause waits"
	register_during_pause = TRUE

// Checkpoint 04.
/datum/unit_test/fire_overhaul/submerged_ignition
	name = "Fire Overhaul - Submerged plating rejects ignition"

/datum/unit_test/fire_overhaul/submerged_ignition/run_fire_test()
	// Set the fixture's submerged state without starting a map flood.
	test_floor.flooded = TRUE
	if(!test_floor.submerged())
		return "The test floor was not submerged."
	test_floor.IgniteTurf(20)
	if(test_floor.turf_fire || length(SSturf_fire.fires) != active_fire_count)
		return "Ordinary ignition created a fire on submerged plating."

/datum/unit_test/fire_overhaul/wet_ignition
	name = "Fire Overhaul - Wet plating absorbs ignition"

/datum/unit_test/fire_overhaul/wet_ignition/run_fire_test()
	// Set the wetness directly so restoring the turf cannot leave a drying callback.
	test_floor.wet = TRUE
	test_floor.IgniteTurf(20)
	if(test_floor.turf_fire || length(SSturf_fire.fires) != active_fire_count)
		return "Ordinary ignition created a fire on wet plating."

/datum/unit_test/fire_overhaul/protected_ignition
	name = "Fire Overhaul - Fire protection blocks ordinary ignition"

/datum/unit_test/fire_overhaul/protected_ignition/run_fire_test()
	test_floor.apply_fire_protection()
	test_floor.IgniteTurf(20)
	if(test_floor.turf_fire || length(SSturf_fire.fires) != active_fire_count)
		return "Ordinary ignition bypassed temporary fire protection."

/datum/unit_test/fire_overhaul/water_turf_suppression
	name = "Fire Overhaul - A measured water dose weakens fire on a turf"

/datum/unit_test/fire_overhaul/water_turf_suppression/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire))
		return "Could not light the fire for turf suppression."

	var/initial_power = fire.fire_power
	apply_test_water(test_floor, 5)
	if(QDELETED(fire) || fire.fire_power >= initial_power)
		return "A small water dose on the turf did not weaken the fire while leaving it lit."

/datum/unit_test/fire_overhaul/water_reignition
	name = "Fire Overhaul - Water extinguishing protects against immediate reignition"

/datum/unit_test/fire_overhaul/water_reignition/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire))
		return "Could not light the fire for the reignition test."

	apply_test_water(fire, 20)
	if(!is_fire_removed(fire))
		return "The water dose did not extinguish the original fire."

	test_floor.IgniteTurf(20)
	if(test_floor.turf_fire || length(SSturf_fire.fires) != active_fire_count)
		return "The water-extinguished turf reignited immediately."

/datum/unit_test/fire_overhaul/water_overkill
	name = "Fire Overhaul - Excess water clears fire registration"

/datum/unit_test/fire_overhaul/water_overkill/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire))
		return "Could not light the fire for the excess-water test."
	apply_test_water(fire, 30)
	if(!is_fire_removed(fire))
		return "Excess water left a fire or a registration."

/datum/unit_test/fire_overhaul/zero_depth_water
	name = "Fire Overhaul - Zero water depth preserves the fire"

/datum/unit_test/fire_overhaul/zero_depth_water/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire))
		return "Could not light the fire for the zero-depth test."
	fire.water_act(0)
	if(QDELETED(fire) || fire != test_floor.turf_fire || fire.fire_power != 20 || !(fire in SSturf_fire.fires))
		return "Water at zero depth affected the fire or its registration."

/datum/unit_test/fire_overhaul/deep_water
	name = "Fire Overhaul - Water at guaranteed extinguishing depth"

/datum/unit_test/fire_overhaul/deep_water/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire))
		return "Could not light the fire for the depth test."
	// The baseline depth-squared roll reaches 100% at a depth of 10.
	fire.water_act(10)
	if(!is_fire_removed(fire))
		return "Water at guaranteed extinguishing depth left a fire or a registration."

// Checkpoint 05.
/datum/unit_test/fire_overhaul/grouped_oxygen
	name = "Fire Overhaul - Oxygen threshold applies per tile in grouped air"

/datum/unit_test/fire_overhaul/grouped_oxygen/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire))
		return "Could not light the fire for the oxygen group test."

	set_test_oxygen(test_floor, 0.25)
	if(fire.process_waste())
		return "A single tile sustained fire with only 0.25 mol of oxygen."
	set_test_oxygen(test_floor, 0.25, group_size = 10)
	if(fire.process_waste())
		return "Grouping tiles sustained fire with only 0.25 mol of oxygen per tile."

/datum/unit_test/fire_overhaul/oxygen_threshold
	name = "Fire Overhaul - Baseline oxygen threshold"

/datum/unit_test/fire_overhaul/oxygen_threshold/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire))
		return "Could not light the fire for the oxygen threshold test."
	set_test_oxygen(test_floor, 0.49)
	if(fire.process_waste())
		return "The fire burned below the 0.5 mol oxygen threshold."
	var/datum/gas_mixture/air = set_test_oxygen(test_floor, 0.5)
	if(!fire.process_waste() || air.get_gas(GAS_OXYGEN) > 0)
		return "The fire did not burn using the available oxygen at the 0.5 mol threshold."

/datum/unit_test/fire_overhaul/magical_vacuum
	name = "Fire Overhaul - Magical fire survives vacuum"

/datum/unit_test/fire_overhaul/magical_vacuum/run_fire_test()
	set_test_oxygen(test_floor, 0)
	var/obj/turf_fire/magical/fire = new(test_floor)
	if(QDELETED(fire))
		return "Could not create the magical fire."

	var/initial_power = fire.fire_power
	fire.Process()
	if(QDELETED(fire) || fire.fire_power != initial_power || test_floor.turf_fire != fire)
		return "The magical fire lost power or went out in vacuum."

/datum/unit_test/fire_overhaul/hotspot_overlap
	name = "Fire Overhaul - Surface fire defers to an active hotspot"

/datum/unit_test/fire_overhaul/hotspot_overlap/run_fire_test()
	test_floor.IgniteTurf(20)
	var/obj/turf_fire/fire = test_floor.turf_fire
	if(QDELETED(fire))
		return "Could not light the surface fire for the hotspot test."

	var/datum/gas_mixture/air = set_test_oxygen(test_floor, 20)
	var/obj/hotspot/hotspot = new(test_floor, 3)
	test_floor.hotspot = hotspot
	fire.Process()
	qdel(hotspot)
	if(QDELETED(fire) || fire.fire_power != 20 || air.get_gas(GAS_OXYGEN) != 20)
		return "The surface fire processed while a hotspot occupied its turf."

// Checkpoint 06.
/datum/unit_test/fire_overhaul/routine_heat_clean_metal
	name = "Fire Overhaul - Routine heat leaves clean metal unlit"

/datum/unit_test/fire_overhaul/routine_heat_clean_metal/run_fire_test()
	set_test_oxygen(test_floor, 20)
	// Expire the timestamp even when the test runs early in world time.
	test_floor.fire_protection = world.time - 300
	test_floor.hotspot_expose(PHORON_MINIMUM_BURN_TEMPERATURE, CELL_VOLUME)
	if(test_floor.turf_fire || test_floor.hotspot || length(SSturf_fire.fires) != active_fire_count)
		return "Routine heat ignited clean plating with no combustible gas or liquid fuel."

// Checkpoint 08.
/datum/unit_test/fire_overhaul/submerged_liquid_fuel
	name = "Fire Overhaul - Failed submerged ignition preserves liquid fuel"

/datum/unit_test/fire_overhaul/submerged_liquid_fuel/run_fire_test()
	set_test_oxygen(test_floor, 20)
	test_floor.flooded = TRUE
	test_floor.fire_protection = world.time - 300
	var/obj/decal/cleanable/liquid_fuel/fuel = new(test_floor, 3, TRUE)
	if(QDELETED(fuel))
		return "Could not place liquid fuel on the submerged test floor."

	test_floor.hotspot_expose(PHORON_MINIMUM_BURN_TEMPERATURE, CELL_VOLUME)
	var/fuel_retained = !QDELETED(fuel) && fuel.loc == test_floor && fuel.amount == 3
	var/fire_created = test_floor.turf_fire || test_floor.hotspot
	if(!QDELETED(fuel))
		qdel(fuel)
	if(fire_created || !fuel_retained)
		return "Ignition on a submerged turf created a fire or consumed its liquid fuel."

/datum/unit_test/fire_overhaul/diagonal_liquid_flash
	name = "Fire Overhaul - Low-intensity fire flashes diagonal liquid fuel"

/datum/unit_test/fire_overhaul/diagonal_liquid_flash/proc/prepare_liquid_route()
	RETURN_TYPE(/turf/simulated/floor)
	for(var/direction in GLOB.cornerdirs)
		var/turf/target = get_step(test_floor, direction)
		var/turf/corner = get_step(test_floor, direction & (NORTH | SOUTH))
		if(can_prepare_fire_floor(target) && can_prepare_fire_floor(corner))
			add_fire_floor(corner)
			return add_fire_floor(target)

/datum/unit_test/fire_overhaul/diagonal_liquid_flash/run_fire_test()
	var/turf/simulated/floor/target = prepare_liquid_route()
	if(!target)
		return "Could not prepare an open orthogonal route to a diagonal floor."

	set_test_oxygen(test_floor, 20)
	set_test_oxygen(target, 20)
	target.fire_protection = world.time - 300
	test_floor.IgniteTurf(2)
	var/obj/turf_fire/source = test_floor.turf_fire
	var/obj/decal/cleanable/liquid_fuel/fuel = new(target, 3, TRUE)
	var/problem
	if(QDELETED(source) || QDELETED(fuel))
		problem = "Could not create the low-power fire and its diagonal liquid fuel target."
	else
		source.Process()
		if(!target.turf_fire || !QDELETED(fuel))
			problem = "The fire did not ignite the diagonal floor and consume its exposed fuel."
	if(!QDELETED(fuel))
		qdel(fuel)
	return problem

// Checkpoint 14.
/datum/unit_test/fire_overhaul/crossing_repeat_guard
	name = "Fire Overhaul - Immediate repeat crossings apply exposure once"

/datum/unit_test/fire_overhaul/crossing_repeat_guard/run_fire_test()
	var/turf/entry = get_space_turf()
	var/mob/living/carbon/human/occupant = new(entry)
	test_floor.IgniteTurf(20)
	if(QDELETED(test_floor.turf_fire))
		qdel(occupant)
		return "Could not light the fire for the crossing test."

	occupant.forceMove(test_floor)
	var/first_stacks = occupant.fire_stacks
	occupant.forceMove(entry)
	occupant.forceMove(test_floor)
	var/repeated_stacks = occupant.fire_stacks
	qdel(occupant)
	if(first_stacks <= 0)
		return "The first crossing through fire did not apply exposure."
	if(repeated_stacks != first_stacks)
		return "Crossing the same fire again immediately added a second exposure."

// Postponed tests.
// Checkpoint 03.
/datum/unit_test/fire_overhaul/intensity_growth
	name = "Fire Overhaul - Intensity growth"
	template = /datum/unit_test/fire_overhaul/intensity_growth

/datum/unit_test/fire_overhaul/fuel_consumption
	name = "Fire Overhaul - Fuel consumption"
	template = /datum/unit_test/fire_overhaul/fuel_consumption

// Checkpoint 07.
/datum/unit_test/fire_overhaul/child_fuel_inheritance
	name = "Fire Overhaul - Child fuel inheritance"
	template = /datum/unit_test/fire_overhaul/child_fuel_inheritance

/datum/unit_test/fire_overhaul/material_spread_chance
	name = "Fire Overhaul - Material spread chance"
	template = /datum/unit_test/fire_overhaul/material_spread_chance

/datum/unit_test/fire_overhaul/deferred_ignition_revalidation
	name = "Fire Overhaul - Deferred ignition revalidation"
	template = /datum/unit_test/fire_overhaul/deferred_ignition_revalidation

// Checkpoint 10.
/datum/unit_test/fire_overhaul/thermal_accumulation_and_cooling
	name = "Fire Overhaul - Thermal accumulation and cooling"
	template = /datum/unit_test/fire_overhaul/thermal_accumulation_and_cooling

// Checkpoint 15.
/datum/unit_test/fire_overhaul/smoke_density
	name = "Fire Overhaul - Smoke density"
	template = /datum/unit_test/fire_overhaul/smoke_density

// Checkpoint 16.
/datum/unit_test/fire_overhaul/smoke_inhalation
	name = "Fire Overhaul - Smoke inhalation"
	template = /datum/unit_test/fire_overhaul/smoke_inhalation

// Checkpoint 19.
/datum/unit_test/fire_overhaul/cookoff_round_consumption
	name = "Fire Overhaul - Cook-off round consumption"
	template = /datum/unit_test/fire_overhaul/cookoff_round_consumption

/datum/unit_test/fire_overhaul/cookoff_burst_limits
	name = "Fire Overhaul - Cook-off burst limits"
	template = /datum/unit_test/fire_overhaul/cookoff_burst_limits

// Checkpoint 22.
/datum/unit_test/fire_overhaul/foam_dose
	name = "Fire Overhaul - Foam dose"
	template = /datum/unit_test/fire_overhaul/foam_dose

/datum/unit_test/fire_overhaul/carbon_dioxide_dose
	name = "Fire Overhaul - Carbon dioxide dose"
	template = /datum/unit_test/fire_overhaul/carbon_dioxide_dose
