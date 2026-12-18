/**
 * The editor session for one custom variant.
 *
 * The editor is a mode of the preferences menu, not a second window: the middleware holds the
 * open document and a `sprite_editor_workspace` mirroring its layers, exposes both through
 * `get_ui_data`, and accepts the same `spriteEditorCommand` actions the in-game pixel editor
 * already speaks. Nothing is written back until "Apply".
 *
 * Layer mapping is fixed: workspace layer N edits `document.outputs[editing_layer_map[N]]`.
 * Structural layer operations (add/delete/move/flatten) are rejected, because the set of
 * layers is the accessory's render layers x colour slots and adding one has no meaning.
 */

/// Open an existing variant in the editor (action handler).
/datum/preference_middleware/custom_accessories/proc/open_editor(list/params, mob/user)
	var/datum/custom_accessory_library/library = get_player_library()
	if(isnull(library))
		return set_feedback("Sprite editing is unavailable.")
	var/key = params["key"]
	if(!library.owns(key))
		return set_feedback("That sprite is no longer in your library.")
	var/datum/custom_accessory_document/document = library.fetch_document(key)
	if(isnull(document))
		return set_feedback("Could not read that sprite's data. It may be corrupt.")
	var/list/problems = document.validate()
	if(length(problems))
		qdel(document)
		// Report the first problem: a generic message made this impossible to diagnose.
		return set_feedback("That sprite's data is not valid: [problems[1]]")
	if(!open_document(document))
		qdel(document)
		return set_feedback("Could not build the editor for that sprite.")
	feedback = null
	return TRUE

/// Take ownership of a document and open a session on it.
/datum/preference_middleware/custom_accessories/proc/open_document(datum/custom_accessory_document/document)
	if(!istype(document))
		return FALSE
	var/list/problems = document.validate()
	if(length(problems))
		// Refusing to open a document is an anomaly worth a log line: the UI reports it, but the
		// reason is only actionable with the specific problem.
		return FALSE

	// A rebuild passes the document we already own; never delete it in that case.
	if(editing_document && editing_document != document)
		QDEL_NULL(editing_document)
	QDEL_NULL(editing_workspace)

	editing_document = document
	editing_key = document.key
	editing_feature_key = document.feature_key
	// Make the in-memory document shadow the on-disk one for as long as the editor is open.
	var/datum/custom_accessory_library/library = get_player_library()
	if(!isnull(library))
		library.open_document = document
	return build_workspace()

/// (Re)build the paint surface from the current document. Safe to call on a live session.
/datum/preference_middleware/custom_accessories/proc/build_workspace()
	if(isnull(editing_document))
		return FALSE

	QDEL_NULL(editing_workspace)

	// Tinted targets are authored in luminance and multiplied by the player's colour at render
	// time, so the editor must refuse non-grey pixels for them.
	var/color_mode = editing_document.is_greyscale() ? SPRITE_EDITOR_COLOR_MODE_GREYSCALE : SPRITE_EDITOR_COLOR_MODE_RGBA

	var/datum/sprite_editor_workspace/workspace = new(
		editing_document.width,
		editing_document.height,
		editing_document.dirs,
		null,
		color_mode,
		SPRITE_EDITOR_ALLOW_UNDO | SPRITE_EDITOR_ALLOW_LAYERS,
		SPRITE_EDITOR_TOOL_PENCIL | SPRITE_EDITOR_TOOL_ERASER | SPRITE_EDITOR_TOOL_DROPPER | SPRITE_EDITOR_TOOL_BUCKET,
	)
	// Replace the default single "Background" layer with one per render layer x colour slot.
	workspace.layers = list()
	editing_layer_map = list()

	for(var/index in 1 to length(editing_document.outputs))
		var/list/entry = editing_document.outputs[index]
		if(!islist(entry))
			continue
		var/list/layer_data = list()
		for(var/pixel_dir in custom_accessory_dirs(editing_document.dirs))
			// One frame at a time: the workspace holds `editing_frame`, and switching frames syncs
			// the current one back into the document first (see set_editing_frame).
			var/list/dir_frames = entry["data"]["[pixel_dir]"]
			layer_data["[pixel_dir]"] = (islist(dir_frames) && length(dir_frames) >= editing_frame) ? dir_frames[editing_frame] : null

		var/label = "[entry["layer"]]"
		if(entry["color"])
			label = "[label] - [entry["color"]]"
		if(entry["inner"])
			label = "[label] (inner)"
		// Only meaningful when the variant bakes more than one state (arousal forms).
		if(istext(entry["state"]) && editing_document.has_multiple_states())
			label = "[entry["state"]]: [label]"
		// Outputs that bake under a different feature-key token (a tail's wag set) would otherwise be
		// indistinguishable from the resting layers they sit next to.
		if(istext(entry["prefix"]) && entry["prefix"] != editing_document.get_icon_prefix())
			label = "[label] ([entry["prefix"]])"

		workspace.layers += list(list("name" = label, "visible" = TRUE, "data" = layer_data))
		editing_layer_map += index

	editing_workspace = workspace
	return TRUE

/// Everything the editor UI needs, or null when no session is open.
/datum/preference_middleware/custom_accessories/proc/build_editor_data()
	if(isnull(editing_workspace) || isnull(editing_document))
		return null
	var/list/data = editing_workspace.sprite_editor_ui_data()
	data["key"] = editing_key
	data["name"] = editing_document.name
	data["feature"] = editing_feature_key
	data["greyscale"] = editing_document.is_greyscale()
	data["canToggleColorSpace"] = editing_document.can_switch_color_space()
	data["colourPreferenceKey"] = get_mutant_colour_preference_key(editing_feature_key)
	data["tints"] = get_editor_tints()
	// How many of the feature's colours this variant uses. Only matrixed parts address their art
	// per slot, so only they can change it.
	data["colourSlots"] = editing_document.get_colour_slot_count()
	data["canChangeColourSlots"] = editing_document.can_change_colour_slot_count()
	data["maxColourSlots"] = length(GLOB.custom_accessory_color_slots)
	// Animation. The editor authors one frame at a time, so the UI needs to know which one, how
	// many there are, and that frame's hold.
	data["frame"] = editing_frame
	data["frameCount"] = frame_count()
	data["frameDelays"] = get_frame_delays()
	data["maxFrames"] = CUSTOM_ACCESSORY_MAX_FRAMES
	data["maxFrameDelay"] = CUSTOM_ACCESSORY_MAX_FRAME_DELAY
	data["loopCount"] = editing_document.get_loop_count()
	data["rewind"] = editing_document.get_rewind()
	data["canvasMin"] = CUSTOM_ACCESSORY_MIN_CANVAS
	data["canvasMax"] = custom_accessories_max_canvas()
	return data

/// The tints the game will multiply this part by, as an ordered list the UI can edit.
/datum/preference_middleware/custom_accessories/proc/get_editor_tints()
	. = list()
	if(isnull(editing_document) || !islist(editing_document.color_layer_names))
		return .
	var/colour_type = get_mutant_color_preference_type(editing_feature_key)
	var/list/colours = colour_type ? preferences.read_preference(colour_type) : null
	if(!islist(colours))
		return .
	for(var/slot_index in editing_document.color_layer_names)
		var/index = text2num(slot_index)
		if(!isnum(index) || index < 1 || index > length(colours))
			continue
		var/colour = colours[index]
		if(!istext(colour))
			continue
		. += list(list(
			"slot" = editing_document.color_layer_names[slot_index],
			"index" = slot_index,
			"colour" = colour,
		))
	return .

/// Switch the part between tinted (greyscale art) and untinted (full-colour art).
/datum/preference_middleware/custom_accessories/proc/set_color_space(list/params, mob/user)
	if(isnull(editing_workspace) || isnull(editing_document))
		return set_feedback("No editor session is open.")
	if(!editing_document.can_switch_color_space())
		return set_feedback(custom_accessory_color_space_refusal(editing_document))

	var/old_hash = editing_document.content_hash
	if(!editing_document.set_greyscale(!!params["greyscale"]))
		return FALSE

	var/datum/custom_accessory_library/library = get_player_library()
	if(isnull(library) || !library.owns(editing_key))
		return set_feedback("This sprite is no longer in your library.")
	if(!library.store_document(editing_document))
		return set_feedback("Could not save the sprite to disk.")
	if(istext(old_hash))
		GLOB.custom_accessory_registry.forget(old_hash)

	prune_preview_cache()
	build_workspace()
	preferences.character_preview_view?.update_body()
	feedback = null
	return TRUE

/// Forward the sprite editor's own commands. Painting only: structural layer edits would
/// desynchronise the workspace from the document.
/datum/preference_middleware/custom_accessories/proc/editor_command(list/params, mob/user)
	if(isnull(editing_workspace))
		return FALSE
	switch(params["command"])
		if("transaction")
			var/list/transaction = params["transaction"]
			if(!islist(transaction))
				return FALSE
			var/transaction_type = transaction["type"]
			// A greyscale part rejects non-grey pixels, which the client can still be holding
			// after a mode switch. Snap instead of refusing, so a stroke is never silently lost.
			if((transaction_type == "pencil" || transaction_type == "bucket") && editing_document?.is_greyscale())
				transaction["color"] = custom_accessory_greyscale_pixel(transaction["color"])
			if(transaction_type == "pencil" || transaction_type == "eraser" || transaction_type == "bucket")
				editing_workspace.new_transaction(transaction)
				schedule_preview_refresh()
				return TRUE
			return FALSE
		if("toggleVisible")
			editing_workspace.toggle_layer_visible(params["layer"])
			return TRUE
		if("undo")
			editing_workspace.undo()
			schedule_preview_refresh()
			return TRUE
		if("redo")
			editing_workspace.redo()
			schedule_preview_refresh()
			return TRUE
	return FALSE

/// Copy the workspace's layers back into the open document, in memory only.
/datum/preference_middleware/custom_accessories/proc/sync_workspace_to_document()
	if(isnull(editing_workspace) || isnull(editing_document))
		return FALSE
	for(var/layer_index in 1 to length(editing_layer_map))
		var/output_index = editing_layer_map[layer_index]
		var/list/entry = editing_document.outputs[output_index]
		var/list/workspace_layer = editing_workspace.layers[layer_index]
		if(!islist(entry) || !islist(workspace_layer))
			continue
		for(var/pixel_dir in custom_accessory_dirs(editing_document.dirs))
			var/list/frame = workspace_layer["data"]["[pixel_dir]"]
			if(islist(frame))
				if(!islist(entry["data"]["[pixel_dir]"]))
					entry["data"]["[pixel_dir]"] = list()
				// Write back the frame being authored; every other frame is left alone, so
				// switching frames or saving cannot flatten an animation.
				while(length(entry["data"]["[pixel_dir]"]) < editing_frame)
					entry["data"]["[pixel_dir]"] += list(custom_accessory_blank_frame(editing_document.width, editing_document.height))
				entry["data"]["[pixel_dir]"][editing_frame] = frame
	editing_document.regenerate_content_hash()
	return TRUE

// ---------------------------------------------------------------------------
// Animation frames
// ---------------------------------------------------------------------------
//
// One frame at a time. The workspace is a single frame's worth of pixel grids, so every frame
// operation syncs the current frame back into the document first and rebuilds the workspace after.
// Everything else in the editor (layers, colour slots, undo, resize) therefore keeps working
// unchanged, and a frame switch is just a different slice of the same document.

/// How many frames the document bakes. Uniform across outputs - `validate()` enforces that - so the
/// first output is authoritative.
/datum/preference_middleware/custom_accessories/proc/frame_count()
	if(isnull(editing_document) || !islist(editing_document.outputs) || !length(editing_document.outputs))
		return 1
	var/list/entry = editing_document.outputs[1]
	if(!islist(entry) || !islist(entry["data"]))
		return 1
	return max(1, length(entry["data"]["[SOUTH]"]))

/// This variant's per-frame delays, padded/trimmed to the frame count so the UI always has one.
/datum/preference_middleware/custom_accessories/proc/get_frame_delays()
	var/count = frame_count()
	. = list()
	if(isnull(editing_document) || !islist(editing_document.outputs) || !length(editing_document.outputs))
		return .
	var/list/entry = editing_document.outputs[1]
	var/list/stored = islist(entry) && islist(entry["delays"]) ? entry["delays"] : null
	for(var/index in 1 to count)
		// Bounds-check the read: `add_frame()` extends outputs one at a time, so a delay list can
		// legitimately be shorter than the frame count for the moment in between.
		var/delay = (islist(stored) && length(stored) >= index) ? stored[index] : null
		. += isnum(delay) ? clamp(round(delay), 1, CUSTOM_ACCESSORY_MAX_FRAME_DELAY) : 1

/**
 * Force one output's delay list to match the document's frame count.
 *
 * Every frame-count change goes through this. Trimming frames without trimming their delays was a
 * real bug: removing frame 1 of two left `delays = [1, 5]` for one frame, so the surviving frame
 * silently inherited the deleted frame's hold.
 */
/datum/preference_middleware/custom_accessories/proc/normalise_delays(list/entry)
	if(!islist(entry))
		return
	var/count = frame_count()
	var/list/delays = islist(entry["delays"]) ? entry["delays"] : list()
	while(length(delays) < count)
		delays += 1
	if(length(delays) > count)
		delays.Cut(count + 1)
	entry["delays"] = delays

/// Switch which frame is being authored. 1-based.
/datum/preference_middleware/custom_accessories/proc/set_editing_frame(list/params, mob/user)
	if(isnull(editing_document) || isnull(editing_workspace))
		return FALSE
	var/index = clamp(round(text2num("[params["frame"]]")), 1, frame_count())
	if(index == editing_frame)
		return FALSE
	// The workspace only holds the frame being edited, so it has to go back before the slice moves.
	if(!sync_workspace_to_document())
		return FALSE
	editing_frame = index
	build_workspace()
	schedule_preview_refresh()
	return TRUE

/// Duplicate the frame being authored and switch to the copy: an animation is nearly always built
/// by shifting one frame, not by drawing each pose from nothing.
/datum/preference_middleware/custom_accessories/proc/add_frame(list/params, mob/user)
	if(isnull(editing_document) || isnull(editing_workspace))
		return FALSE
	if(frame_count() >= CUSTOM_ACCESSORY_MAX_FRAMES)
		return set_feedback("A variant can hold at most [CUSTOM_ACCESSORY_MAX_FRAMES] frames.")
	if(!sync_workspace_to_document())
		return FALSE

	for(var/list/entry as anything in editing_document.outputs)
		if(!islist(entry) || !islist(entry["data"]))
			continue
		for(var/pixel_dir in custom_accessory_dirs(editing_document.dirs))
			var/list/frames = entry["data"]["[pixel_dir]"]
			if(!islist(frames))
				continue
			var/list/source = frames[editing_frame]
			var/list/copy = list()
			for(var/row_index in 1 to length(source))
				copy += list(LAZYCOPY(source[row_index]))
			frames += list(copy)
		normalise_delays(entry)

	editing_frame = frame_count()
	editing_document.regenerate_content_hash()
	build_workspace()
	schedule_preview_refresh()
	return TRUE

/// Drop the frame being authored. A variant always keeps at least one.
/datum/preference_middleware/custom_accessories/proc/remove_frame(list/params, mob/user)
	if(isnull(editing_document) || isnull(editing_workspace))
		return FALSE
	if(frame_count() <= 1)
		return set_feedback("A variant needs at least one frame.")
	if(!sync_workspace_to_document())
		return FALSE

	for(var/list/entry as anything in editing_document.outputs)
		if(!islist(entry) || !islist(entry["data"]))
			continue
		for(var/pixel_dir in custom_accessory_dirs(editing_document.dirs))
			var/list/frames = entry["data"]["[pixel_dir]"]
			if(islist(frames) && length(frames) > 1)
				frames.Cut(editing_frame, editing_frame + 1)
		// Cut the delay that belonged to the removed frame before normalising.
		var/list/delays = islist(entry["delays"]) ? entry["delays"] : list()
		if(length(delays) >= editing_frame)
			delays.Cut(editing_frame, editing_frame + 1)
		entry["delays"] = delays
		normalise_delays(entry)

	editing_frame = clamp(editing_frame, 1, frame_count())
	editing_document.regenerate_content_hash()
	build_workspace()
	schedule_preview_refresh()
	return TRUE

/**
 * Wipe every pixel of the frame being authored, leaving the teeth of the other frames alone.
 *
 * The workspace grids ARE the document's frame grids (shared list references, which is what makes
 * `sync_workspace_to_document()` a copy at all), so clearing the workspace is the whole job. The
 * confirmation is the UI's: this proc does it without asking.
 */
/datum/preference_middleware/custom_accessories/proc/clear_frame(list/params, mob/user)
	if(isnull(editing_workspace) || isnull(editing_document))
		return FALSE
	var/cleared = FALSE
	for(var/layer_index in 1 to length(editing_workspace.layers))
		var/list/workspace_layer = editing_workspace.layers[layer_index]
		if(!islist(workspace_layer) || !islist(workspace_layer["data"]))
			continue
		for(var/pixel_dir in custom_accessory_dirs(editing_document.dirs))
			var/list/grid = workspace_layer["data"]["[pixel_dir]"]
			if(!islist(grid))
				continue
			for(var/y in 1 to length(grid))
				var/list/row = grid[y]
				if(!islist(row))
					continue
				for(var/x in 1 to length(row))
					row[x] = CUSTOM_ACCESSORY_TRANSPARENT
			cleared = TRUE
	if(!cleared)
		return FALSE
	// Keep the document and workspace in step even though they usually share their grids.
	sync_workspace_to_document()
	schedule_preview_refresh()
	return TRUE

/**
 * The two animation hints, which live on the document rather than per frame.
 *
 * Neither can be verified from DM (rust_g's reader drops both), so these are exposed as raw controls
 * and the result has to be judged in game. `loop` of 0 omits the key.
 */
/datum/preference_middleware/custom_accessories/proc/set_loop(list/params, mob/user)
	if(isnull(editing_document))
		return FALSE
	var/value = clamp(round(text2num("[params["loop"]]")), 0, 100)
	editing_document.carry["loop_count"] = value
	editing_document.regenerate_content_hash()
	schedule_preview_refresh()
	return TRUE

/datum/preference_middleware/custom_accessories/proc/set_rewind(list/params, mob/user)
	if(isnull(editing_document))
		return FALSE
	editing_document.carry["rewind"] = params["rewind"] ? TRUE : FALSE
	editing_document.regenerate_content_hash()
	schedule_preview_refresh()
	return TRUE

/// Set how long the frame being authored is held, in DMI tenths of a second.
/datum/preference_middleware/custom_accessories/proc/set_frame_delay(list/params, mob/user)
	if(isnull(editing_document) || !islist(editing_document.outputs))
		return FALSE
	var/value = clamp(round(text2num("[params["delay"]]")), 1, CUSTOM_ACCESSORY_MAX_FRAME_DELAY)
	if(!isnum(value))
		return FALSE
	for(var/list/entry as anything in editing_document.outputs)
		if(!islist(entry))
			continue
		normalise_delays(entry)
		var/list/delays = entry["delays"]
		delays[editing_frame] = value
		entry["delays"] = delays
	editing_document.regenerate_content_hash()
	// The hold changes what the player sees, so the preview has to be rebuilt too.
	schedule_preview_refresh()
	return TRUE

/**
 * Draw the unsaved editor contents on the character preview. Nothing is written to disk.
 *
 * The open document already shadows the on-disk copy (see custom_accessory_library), so a plain
 * rebuild resolves the in-progress art: no special-casing anywhere downstream.
 *
 * On demand rather than per stroke: this re-applies preferences and rebuilds the preview, and
 * each distinct edit state costs a bake plus a limb-icon cache entry.
 */
/datum/preference_middleware/custom_accessories/proc/preview_unsaved_edits()
	if(isnull(editing_workspace) || isnull(editing_document))
		return FALSE
	var/atom/movable/screen/map_view/char_preview/view = preferences.character_preview_view
	var/mob/living/carbon/human/preview = view?.body
	if(!istype(preview) || !istype(view))
		return FALSE
	if(!sync_workspace_to_document())
		return FALSE

	// Force the new edit state to be resolved rather than served from the icon cache, and drop
	// the previous state's entries so painting does not grow the shared cache forever.
	prune_preview_cache()
	preview_cache_needle = "custom_[editing_document.content_hash]"

	view.update_body()
	custom_accessory_refresh_appearance(preview)
	view.refresh_flattened_appearance()
	feedback = null
	return TRUE

/**
 * Ask for a live-preview rebuild once painting pauses.
 *
 * A rebuild bakes the art and re-flattens the whole body, so doing it per pixel would burn CPU
 * and churn the icon caches; doing it once per burst keeps the loop tight instead. The previous
 * state's cache entries are pruned by preview_unsaved_edits(), so this cannot grow them.
 */
/datum/preference_middleware/custom_accessories/proc/schedule_preview_refresh()
	if(isnull(editing_workspace) || isnull(editing_document))
		return FALSE
	// A pending flush will pick up these pixels too.
	if(preview_refresh_timer)
		return TRUE
	preview_refresh_timer = addtimer(CALLBACK(src, PROC_REF(flush_preview_refresh)), CUSTOM_ACCESSORY_PREVIEW_REFRESH_DELAY, TIMER_STOPPABLE)
	return TRUE

/datum/preference_middleware/custom_accessories/proc/flush_preview_refresh()
	preview_refresh_timer = null
	if(isnull(editing_workspace) || isnull(editing_document))
		return
	preview_unsaved_edits()

/// Drop the limb icons created for the previous preview state. The shared limb icon cache has no
/// eviction, and every edit state gets its own render key, so this is what keeps painting from
/// growing it without bound.
/datum/preference_middleware/custom_accessories/proc/prune_preview_cache()
	if(!istext(preview_cache_needle))
		return 0
	var/mob/living/carbon/human/preview = preferences.character_preview_view?.body
	var/removed = istype(preview) ? preview.custom_accessory_forget_cached_limbs(preview_cache_needle) : 0
	preview_cache_needle = null
	return removed


/// Commit the workspace back into the document, persist it, and refresh the preview.
/datum/preference_middleware/custom_accessories/proc/apply_editor(list/params, mob/user)
	if(isnull(editing_workspace) || isnull(editing_document))
		return FALSE
	var/datum/custom_accessory_library/library = get_player_library()
	if(isnull(library) || !library.owns(editing_key))
		return set_feedback("This sprite is no longer in your library, so the edit was not saved.")

	var/old_hash = editing_document.content_hash
	if(!sync_workspace_to_document())
		return set_feedback("Could not read the editor contents.")
	if(!library.store_document(editing_document))
		return set_feedback("Could not save the sprite to disk.")
	if(istext(old_hash) && old_hash != editing_document.content_hash)
		GLOB.custom_accessory_registry.forget(old_hash)

	custom_accessory_refresh_appearance(preferences.character_preview_view?.body)
	discard_editor()
	feedback = null
	return TRUE

/// Why this variant may not change colour space, in words a player can act on.
/proc/custom_accessory_color_space_refusal(datum/custom_accessory_document/document)
	var/list/spaces = custom_accessory_feature_color_spaces(document.feature_key)
	var/feature_name = document.feature_key
	if(document.is_greyscale() && length(document.color_layer_names) > 1)
		return "This part uses several colour slots, so it has to stay tinted by your character colours."
	if(spaces["tinted"] && !spaces["untinted"])
		return "Every [feature_name] variant is tinted by your character colours, so this one cannot keep its own colours."
	if(!spaces["tinted"] && spaces["untinted"])
		return "No [feature_name] variant uses your character colours, so this one cannot be tinted."
	return "This part cannot change colour space."

/// Redraw the character preview from scratch. The live preview depends on a chain of caches
/// that a manually triggered redraw can cut through, and it gives the player an escape hatch
/// when something has gone stale.
/datum/preference_middleware/custom_accessories/proc/refresh_preview(list/params, mob/user)
	var/mob/living/carbon/human/preview = preferences.character_preview_view?.body
	if(!istype(preview))
		return set_feedback("There is no character preview to refresh.")
	// With the editor open, "refresh" means "show me what I have painted so far".
	if(!isnull(editing_workspace))
		return preview_unsaved_edits()
	preferences.character_preview_view.update_body()
	custom_accessory_refresh_appearance(preview)
	preferences.character_preview_view.refresh_flattened_appearance()
	feedback = null
	return TRUE

/// Change how many of the feature's colours this variant uses (1..3).
/datum/preference_middleware/custom_accessories/proc/set_colour_slots(list/params, mob/user)
	if(isnull(editing_workspace) || isnull(editing_document))
		return set_feedback("No editor session is open.")
	if(!editing_document.can_change_colour_slot_count())
		return set_feedback("This part does not use changeable colour slots.")

	var/count = text2num(params["count"])
	if(!isnum(count))
		return FALSE

	// Reducing the count deletes the art of the dropped slots. The UI confirms that before it
	// gets here, and the outcome is reported, so it is never silent.
	var/discarding = editing_document.colour_slots_have_art(count)
	var/old_hash = editing_document.content_hash
	if(!editing_document.set_colour_slot_count(count))
		return FALSE

	var/datum/custom_accessory_library/library = get_player_library()
	if(isnull(library) || !library.owns(editing_key))
		return set_feedback("This sprite is no longer in your library.")
	if(!library.store_document(editing_document))
		return set_feedback("Could not save the sprite to disk.")
	if(istext(old_hash))
		GLOB.custom_accessory_registry.forget(old_hash)

	prune_preview_cache()
	// Rebuild so the added/removed colour layers show up in the layer list, then redraw with the
	// new slot set. Without this the editor keeps painting into surfaces that no longer bake.
	build_workspace()
	preferences.character_preview_view?.update_body()
	custom_accessory_refresh_appearance(preferences.character_preview_view?.body)
	preferences.character_preview_view?.refresh_flattened_appearance()
	feedback = discarding ? "Now using [count] colour[count == 1 ? "" : "s"]; the removed colours' pixels are gone." : null
	return TRUE

/// Resize the canvas. Pixels that no longer fit are cropped from the right/bottom.
/datum/preference_middleware/custom_accessories/proc/resize_canvas(list/params, mob/user)
	if(isnull(editing_workspace) || isnull(editing_document))
		return set_feedback("No editor session is open.")

	var/new_width = text2num(params["width"])
	var/new_height = text2num(params["height"])
	if(!isnum(new_width) || !isnum(new_height))
		return FALSE

	var/old_hash = editing_document.content_hash
	if(!editing_document.resize_canvas(new_width, new_height))
		return FALSE

	var/datum/custom_accessory_library/library = get_player_library()
	if(isnull(library) || !library.owns(editing_key))
		return set_feedback("This sprite is no longer in your library.")
	if(!library.store_document(editing_document))
		return set_feedback("Could not save the sprite to disk.")
	if(istext(old_hash))
		GLOB.custom_accessory_registry.forget(old_hash)

	prune_preview_cache()
	build_workspace()
	preferences.character_preview_view?.update_body()
	custom_accessory_refresh_appearance(preferences.character_preview_view?.body)
	preferences.character_preview_view?.refresh_flattened_appearance()
	feedback = null
	return TRUE

/// Point the character preview at the direction being edited, so the player paints one thing and
/// sees the same thing. This mirrors the preferences menu's own rotate action, which only moves
/// the preview view's `dir` - turning the map view is what rotates the rendered character.
/datum/preference_middleware/custom_accessories/proc/set_preview_dir(list/params, mob/user)
	var/new_dir = text2num(params["dir"])
	if(!(new_dir in list(NORTH, SOUTH, EAST, WEST)))
		return FALSE
	var/atom/movable/screen/map_view/char_preview/view = preferences?.character_preview_view
	if(isnull(view))
		return FALSE
	// Off-by-90 from the rotate action's `turn(dir, -90)`: a cardinal direction is already exact.
	view.setDir(new_dir)
	return TRUE

/// Horizontally mirror one frame of pixel data.
///
/// Every row is reversed, so a pixel at column x lands on `width + 1 - x`. That trailing
/// "+ 1" is the whole trick: mirroring without it shifts the result by a single pixel and
/// reads index 0 for the last column. Row order is untouched - this mirrors left to right.
/proc/custom_accessory_flip_frame(list/frame)
	if(!islist(frame))
		return null
	var/list/flipped = list()
	for(var/y in 1 to length(frame))
		var/list/row = frame[y]
		if(!islist(row))
			flipped += list(null)
			continue
		var/row_length = length(row)
		var/list/new_row = list()
		for(var/x in 1 to row_length)
			new_row += row[row_length + 1 - x]
		flipped += list(new_row)
	return flipped

/// Copy the direction being viewed onto its opposite with a horizontal flip: west becomes
/// east's art and east becomes west's. Only the target direction is replaced, so drawing one
/// side and mirroring it never destroys the work in progress. Not undoable - the workspace
/// history only covers single-direction strokes.
/datum/preference_middleware/custom_accessories/proc/mirror_dirs(list/params, mob/user)
	if(isnull(editing_workspace) || isnull(editing_document))
		return FALSE
	var/source_dir = text2num(params["dir"])
	var/target_dir
	if(source_dir == WEST)
		target_dir = EAST
	else if(source_dir == EAST)
		target_dir = WEST
	else
		return set_feedback("Only the west and east views can be mirrored onto each other.")
	if(!(source_dir in custom_accessory_dirs(editing_document.dirs)))
		return set_feedback("That sprite does not have a west or east view to mirror.")
	for(var/list/layer in editing_workspace.layers)
		var/list/source = layer["data"]["[source_dir]"]
		if(!islist(source))
			continue
		layer["data"]["[target_dir]"] = custom_accessory_flip_frame(source)
	if(!sync_workspace_to_document())
		return set_feedback("Could not read the editor contents.")
	// The preview only exists while the preferences menu is open; the mirror itself is already
	// committed to the document by this point.
	if(!isnull(preferences?.character_preview_view))
		preview_unsaved_edits()
	return TRUE

/// Close without saving (action handler).
/datum/preference_middleware/custom_accessories/proc/close_editor(list/params, mob/user)
	var/datum/custom_accessory_document/document = editing_document
	var/feature_key = editing_feature_key
	var/key = editing_key

	// Judge "did the player draw anything" on the workspace, which is what they would have applied.
	var/had_art = FALSE
	if(!isnull(document))
		sync_workspace_to_document()
		had_art = document.has_any_art()

	prune_preview_cache()
	discard_editor()
	// Drop any unsaved preview so the character goes back to the saved variant.
	var/atom/movable/screen/map_view/char_preview/view = preferences.character_preview_view
	view?.update_body()
	custom_accessory_refresh_appearance(view?.body)
	view?.refresh_flattened_appearance()

	// Cancelling a variant that was never painted would leave the character wearing an empty
	// sprite. Drop it and put back whatever this feature was showing before instead.
	if(!had_art && istext(key) && istext(feature_key))
		var/datum/custom_accessory_library/library = get_player_library()
		if(!isnull(library))
			var/list/entry = library.get_entry(key)
			var/content_hash = islist(entry) ? entry["content_hash"] : null
			if(library.remove(key) && istext(content_hash))
				GLOB.custom_accessory_registry.forget(content_hash)
		custom_accessory_revert_selection(make_custom_accessory_name(key), feature_key)
		set_feedback("Nothing was drawn on that sprite, so it was discarded.")
	return TRUE

/// Drop the session, discarding unsaved changes.
/datum/preference_middleware/custom_accessories/proc/discard_editor()
	if(preview_refresh_timer)
		deltimer(preview_refresh_timer)
		preview_refresh_timer = null
	var/datum/custom_accessory_library/library = get_player_library()
	if(!isnull(library) && library.open_document == editing_document)
		library.open_document = null
	QDEL_NULL(editing_workspace)
	QDEL_NULL(editing_document)
	editing_key = null
	editing_feature_key = null
	editing_layer_map = null
