/**
 * Seeding a custom variant from an existing stock accessory.
 *
 * "Create my own" starts from the variant you already picked: its metadata is carried over
 * by `carry_metadata_from()`, and its art is imported layer by layer into the document's
 * pixel grids so the editor opens on something recognisable.
 *
 * Import is deliberately all-or-nothing: if the stock art doesn't fit the canvas, seeding
 * fails and the caller starts from a blank canvas instead of silently cropping the player's
 * sprite.
 */

/// DMI metadata entry for one icon state, or null. `["dirs"]` is 1 or 4.
/proc/custom_accessory_stock_state_info(icon_file, state_name)
	if(isnull(icon_file) || !istext(state_name))
		return null
	var/list/metadata = icon_metadata(icon_file)
	if(!islist(metadata) || !islist(metadata["states"]))
		return null
	for(var/list/state_data as anything in metadata["states"])
		if(state_data["name"] == state_name)
			return state_data
	return null

/// Coerce whatever GetPixel() handed us into the `#rrggbbaa` form the document stores.
/proc/custom_accessory_normalize_pixel(raw)
	if(!istext(raw) || !length(raw))
		return CUSTOM_ACCESSORY_TRANSPARENT
	var/pixel = raw
	if(copytext(pixel, 1, 2) != "#")
		pixel = "#[pixel]"
	if(length(pixel) == 7)
		pixel += "ff"
	if(!custom_accessory_valid_pixel(pixel))
		return CUSTOM_ACCESSORY_TRANSPARENT
	return pixel

/// Frame dimensions declared by a DMI, or null.
/proc/custom_accessory_dmi_dimensions(icon_file)
	if(isnull(icon_file))
		return null
	var/list/metadata = icon_metadata(icon_file)
	if(!islist(metadata) || !isnum(metadata["width"]) || !isnum(metadata["height"]))
		return null
	return list("width" = metadata["width"], "height" = metadata["height"])

/// Replace this document's outputs with an import of `seed`'s art. Returns FALSE (leaving the
/// document untouched) if the seed can't be imported faithfully.
/datum/custom_accessory_document/proc/seed_from_stock(datum/sprite_accessory/seed, size = null)
	if(!istype(seed))
		return FALSE

	// Metadata first, unconditionally. A failed import must still leave a usable, renderable
	// document (blank canvas with the right state name and colour slots); bailing before this
	// produced documents with an empty icon_state that could never validate or be opened.
	carry_metadata_from(seed)
	if(!istext(icon_state) || !length(icon_state))
		icon_state = "custom"

	if(isnull(seed.icon) || seed.icon_state == SPRITE_ACCESSORY_NONE)
		return FALSE

	// Hair-family art has one state per icon named after the accessory itself, with no render
	// layers to iterate, so it imports through its own path.
	if(state_naming == CUSTOM_ACCESSORY_NAMING_FLAT)
		return seed_flat_from_stock(seed)

	var/list/dimensions = custom_accessory_dmi_dimensions(seed.icon)
	if(isnull(dimensions))
		return FALSE
	var/stock_width = dimensions["width"]
	var/stock_height = dimensions["height"]
	if(stock_width != (seed.dimension_x || stock_width) || stock_height != (seed.dimension_y || stock_height))
		// The declared dimensions disagree with the file; trust the file.
		stock_width = dimensions["width"]
		stock_height = dimensions["height"]
	if(stock_width > custom_accessories_max_canvas() || stock_height > custom_accessories_max_canvas())
		return FALSE

	// Metadata first: it decides the icon_state / prefix / colour slots used for naming below.
	if(!carry_metadata_from(seed))
		return FALSE

	width = stock_width
	height = stock_height
	dirs = 4

	var/list/seed_slots = LAZYCOPY(seed.color_layer_names) || list()
	var/list/layers = islist(seed.relevent_layers) ? seed.relevent_layers : list()
	if(!length(layers))
		return FALSE

	// Build into a scratch list and only commit if at least one layer imported.
	var/list/scratch = outputs
	outputs = list()
	color_layer_names = list()

	var/imported = 0
	var/list/own_prefixes = list()
	for(var/state_prefix in get_state_prefixes())
		var/imported_this_prefix = 0
		for(var/layer in layers)
			if(length(seed_slots))
				for(var/slot_index in seed_slots)
					imported_this_prefix += import_stock_layer(seed, layer, seed_slots[slot_index], FALSE, null, null, state_prefix)
			else
				imported_this_prefix += import_stock_layer(seed, layer, null, FALSE, null, null, state_prefix)
			if(seed.has_inner)
				imported_this_prefix += import_stock_layer(seed, layer, null, TRUE, null, null, state_prefix)
		if(!imported_this_prefix)
			// The source has no art under this prefix. A tail whose icon ships no `waggingtail` states
			// still has to draw *something* while wagging, or the tail vanishes mid-emote - so copy
			// the resting art in and let the player repaint it in the editor.
			own_prefixes += state_prefix
		else
			imported += imported_this_prefix

	// Copy fallback for any prefix the art does not carry.
	for(var/state_prefix in own_prefixes)
		for(var/list/entry as anything in outputs.Copy())
			if(entry["prefix"] != get_icon_prefix())
				continue
			var/list/copy = create_output(entry["layer"], entry["color"], entry["inner"], entry["state"], state_prefix)
			for(var/pixel_dir in custom_accessory_dirs(dirs))
				var/list/frames = list()
				for(var/list/frame as anything in entry["data"]["[pixel_dir]"])
					var/list/frame_copy = list()
					for(var/list/row as anything in frame)
						frame_copy += list(LAZYCOPY(row))
					frames += list(frame_copy)
				copy["data"]["[pixel_dir]"] = frames
			copy["delays"] = LAZYCOPY(entry["delays"])
			imported++

	// Art whose state names carry runtime tokens (genital size/arousal) never matches our naming
	// exactly, so fall back to a representative state per layer: the player gets the stock art
	// they were looking at rather than an empty canvas.
	if(!imported && length(get_state_suffixes()))
		for(var/layer in layers)
			imported += import_stock_representative(seed, layer, size)

	if(!imported)
		// Nothing matched: restore whatever we started with so a failed import is a no-op.
		outputs = scratch
		color_layer_names = list()
		return FALSE

	// Only declare the colour slots we actually imported a layer for.
	var/list/used_slots = list()
	for(var/slot_index in seed_slots)
		for(var/list/entry as anything in outputs)
			if(entry["color"] == seed_slots[slot_index])
				used_slots[slot_index] = seed_slots[slot_index]
				break
	color_layer_names = used_slots
	return TRUE

/**
 * Import hair-family art: one state, named after the accessory, drawn in every direction.
 *
 * There is no layer or colour axis here - the game tints the whole sprite with the player's hair
 * colour - so the document keeps a single output whose state is the seed's `icon_state`.
 */
/datum/custom_accessory_document/proc/seed_flat_from_stock(datum/sprite_accessory/seed)
	var/list/dimensions = custom_accessory_dmi_dimensions(seed.icon)
	if(isnull(dimensions))
		return FALSE
	if(dimensions["width"] > custom_accessories_max_canvas() || dimensions["height"] > custom_accessories_max_canvas())
		return FALSE

	width = dimensions["width"]
	height = dimensions["height"]
	dirs = 4
	outputs = list()
	color_layer_names = list()

	// One output, one layer. The layer name is internal bookkeeping (never part of a flat state
	// name), and validation requires it to exist.
	var/imported = import_stock_layer(seed, "FLAT", null, FALSE, seed.icon_state, seed.icon_state)
	if(!imported)
		return FALSE
	return TRUE

/// Whether a state name addresses one of our render layers, with or without a colour suffix.
/proc/state_matches_layer(state_name, tail)
	if(cmptext(copytext(state_name, -length(tail)), tail))
		return TRUE
	for(var/slot in GLOB.custom_accessory_color_slots)
		var/suffixed = "[tail]_[slot]"
		if(cmptext(copytext(state_name, -length(suffixed)), suffixed))
			return TRUE
	return FALSE

/// Import one icon state of the seed into an output entry. Returns 1 if anything was imported.
/**
 * Import the most complete stock state for one layer when our own state naming does not match.
 *
 * Genital art is named `m_<key>_<type>_<size>_<layer>`, so no single state corresponds to our
 * `m_<key>_<state>_<layer>`. Scanning for states that start with our prefix and end with the
 * layer, then taking the last one, picks the largest form - closer to what the player sees on the
 * character than an empty canvas.
 */
/datum/custom_accessory_document/proc/import_stock_representative(datum/sprite_accessory/seed, layer, size = null)
	var/list/suffixes = get_state_suffixes()
	if(!length(suffixes) || isnull(seed.icon))
		return 0
	var/list/all_states = icon_states(new /icon(seed.icon))
	if(!islist(all_states))
		return 0

	var/tail = "_[layer]"

	// The seed's own type has to be part of the prefix: `m_breasts_` alone also matches quad and
	// sextuple, and "the last match" then lands on a completely different shape. Only fall back to
	// the bare feature key when the type-specific form has no states at all.
	var/list/prefixes = list()
	if(istext(seed.icon_state) && length(seed.icon_state))
		prefixes += "m_[get_icon_prefix()]_[seed.icon_state]_"
	prefixes += "m_[get_icon_prefix()]_"

	// Vagina art is `m_vagina_<type>_<0|1>_<layer>`, where the flag *is* the aroused form. Import
	// both so the aroused state is not left blank while the normal one has art. (Other organs use
	// that slot for size, where importing 0 and 1 as two states would be wrong.)
	if(get_icon_prefix() == ORGAN_SLOT_VAGINA && istext(seed.icon_state) && length(seed.icon_state) && length(suffixes) > 1)
		var/imported_forms = 0
		for(var/index in 1 to min(2, length(suffixes)))
			var/form_state = "m_[get_icon_prefix()]_[seed.icon_state]_[index - 1]_[layer]"
			if(icon_exists(seed.icon, form_state))
				imported_forms += import_stock_layer(seed, layer, null, FALSE, form_state, suffixes[index])
		if(imported_forms)
			return imported_forms

	// Prefer the exact state the character is currently showing, so editing starts from the art
	// the player is looking at rather than the largest form.
	if(isnum(size) && istext(seed.icon_state) && length(seed.icon_state))
		for(var/size_token in list("[round(size)]", "[FLOOR(size, 1)]"))
			var/exact = "m_[get_icon_prefix()]_[seed.icon_state]_[size_token]_[layer]"
			if(icon_exists(seed.icon, exact))
				var/imported_exact = import_stock_layer(seed, layer, null, FALSE, exact, suffixes[1])
				if(imported_exact)
					return imported_exact

	// Some diaries suffix every state with a colour slot (`m_penis_tapered_3_0_FRONT_primary`)
	// while others do not (`m_penis_human_1_0_FRONT`), so the layer match has to allow an optional
	// trailing colour token - otherwise the colour-addressed types never match and import blank.
	var/list/matches = list()
	for(var/prefix in prefixes)
		for(var/state_name in all_states)
			if(findtext(state_name, prefix) != 1)
				continue
			if(!state_matches_layer("[state_name]", tail))
				continue
			matches += state_name
		if(length(matches))
			break
	if(!length(matches))
		return 0

	// Sizes climb (0..N), so the last match is the largest form of the part.
	var/imported = import_stock_layer(seed, layer, null, FALSE, matches[length(matches)], suffixes[1])
	if(has_inner)
		for(var/state_name in all_states)
			if(findtext(state_name, "m_[get_icon_prefix()]inner_") != 1 || !cmptext(copytext(state_name, -length(tail)), tail))
				continue
			imported += import_stock_layer(seed, layer, null, TRUE, state_name, suffixes[1])
			break
	return imported

/**
 * Find the state an icon actually ships for a layer, when the canonical name is absent.
 *
 * State names are usually `[gender]_[feature key]_[icon_state]_[layer]`, but not always: fish tails
 * carry `key = "tail"` with no `feature_key_override`, yet ship `m_fish_tail_simple_BEHIND` - their
 * icon simply names things its own way. Since a player cannot change source art, the right response
 * is to import what is there, not to refuse. Matches on the state's tail (`_[icon_state]_[layer]`),
 * preferring the male-prefixed form, and ignores the gender prefix otherwise.
 */
/proc/custom_accessory_match_stock_state(icon_file, stem_state, layer, colour)
	if(isnull(icon_file) || !istext(stem_state) || !istext(layer))
		return null
	var/suffix = "_[stem_state]_[layer]"
	if(istext(colour))
		suffix += "_[colour]"
	var/list/states = icon_states(new /icon(icon_file))
	if(!islist(states))
		return null
	var/fallback
	for(var/state in states)
		if(!cmptext(copytext(state, -length(suffix)), suffix))
			continue
		if(findtext(state, "m_") == 1)
			return state
		if(isnull(fallback))
			fallback = state
	return fallback

/datum/custom_accessory_document/proc/import_stock_layer(datum/sprite_accessory/seed, layer, colour, is_inner, state_name_override, target_state, prefix = null)
	var/list/descriptor = list("layer" = layer, "color" = colour, "inner" = is_inner, "state" = target_state, "prefix" = prefix)
	var/state_name = state_name_override || build_state_name("m", descriptor)
	if(!icon_exists(seed.icon, state_name))
		// Not where our naming says it should be: look for the state the icon actually has.
		state_name = custom_accessory_match_stock_state(seed.icon, istext(target_state) ? target_state : icon_state, layer, colour)
		if(!state_name)
			return 0
	return import_icon_state(seed.icon, state_name, layer, colour, is_inner, target_state, prefix)

/**
 * Copy one icon state of `icon_file` into a new output entry of this document.

 * Split out of `import_stock_layer()` because a bodypart's art does not come from a
 * `/datum/sprite_accessory`: it lives on the bodypart type's own icon under
 * `[limb_id]_[body_zone][_gender]`, so there is no document-wide state name to build.
 */
/**
 * A metadata-stripped copy of `icon_file`, as an /icon covering the whole sheet, or null.
 *
 * Without DMI metadata BYOND reads the PNG at its literal size instead of slicing it into 32x32
 * cells, which is what makes individual frames addressable. Always a copy - the source may be a
 * resource file that must not be touched.
 */
/proc/custom_accessory_stock_sheet(icon_file)
	if(isnull(icon_file))
		return null
	var/path = "tmp/custom_accessory_sheet_[world.timeofday]_[rand(1, 999999)].png"
	var/copied = fcopy(icon_file, path)
	if(!copied || !fexists(path))
		if(fexists(path))
			fdel(path)
		return null
	// A file with no metadata is already a bare sheet; strip reports an error for it, which is fine.
	rustg_dmi_strip_metadata(path)
	var/icon/sheet = new(path)
	fdel(path)
	return sheet

/**
 * The sheet row (top-down, 0-based) whose cell matches `reference`, or -1.
 *
 * Scans in cell-height steps. Cells in a DMI sheet are aligned to multiples of their own height, so
 * every candidate block starts on such a multiple; the comparison is what makes it safe, since a
 * wrong guess simply fails to match.
 */
/proc/custom_accessory_match_sheet_row(icon/sheet, icon/reference, cell_width, cell_height)
	if(isnull(sheet) || isnull(reference))
		return -1
	var/sheet_height = sheet.Height()
	for(var/top_down_row = 0, top_down_row <= sheet_height - cell_height, top_down_row += cell_height)
		var/matches = TRUE
		for(var/y in 1 to cell_height)
			// Bottom-up read of a top-down block.
			var/sheet_y = sheet_height - (top_down_row + (y - 1))
			for(var/x in 1 to cell_width)
				var/expected = custom_accessory_normalize_pixel(reference.GetPixel(x, cell_height + 1 - y))
				if(custom_accessory_normalize_pixel(sheet.GetPixel(x, sheet_y)) != expected)
					matches = FALSE
					break
			if(!matches)
				break
		if(matches)
			return top_down_row
	return -1

/datum/custom_accessory_document/proc/import_icon_state(icon_file, state_name, layer, colour, is_inner, target_state, prefix = null)
	if(isnull(icon_file) || !istext(state_name) || !icon_exists(icon_file, state_name))
		return 0

	var/list/info = custom_accessory_stock_state_info(icon_file, state_name)
	var/source_dirs = islist(info) ? (info["dirs"] || 1) : 1

	// Frames ARE imported, via a metadata-stripped copy of the icon.
	//
	// `icon(icon, state, dir, frame)` is documented with a frame argument but ignores it on a DMI read
	// (frames 0, 1 and 2 of a two-frame state all return frame 1, and an out-of-range index returns an
	// empty icon). What does work: `rustg_dmi_strip_metadata()` on a copy turns the DMI into a plain
	// PNG of the whole sheet, and then the cells are addressable by offset - frames across,
	// directions down, which is the DMI convention. Verified: frame 1 red / frame 2 green read back
	// exactly.
	//
	// The state's own row offset inside the sheet comes from walking the metadata in file order,
	// because a sheet stacks states vertically. That walk is checked against the frame 1 cell that
	// `icon()` gives us, which is known good - if they disagree, this falls back to importing a
	// single frame rather than importing garbage.
	var/list/source_delays = islist(info) && islist(info["delay"]) ? info["delay"] : null
	var/source_frames = max(1, length(source_delays))
	if(source_frames > CUSTOM_ACCESSORY_MAX_FRAMES)
		source_frames = CUSTOM_ACCESSORY_MAX_FRAMES

	var/icon/sheet
	if(source_frames > 1)
		sheet = custom_accessory_stock_sheet(icon_file)
		// No metadata walk here any more: it had to assume one cell height for every state in the
		// file, and `tails.dmi` mixes sizes, so its running offset drifted and it vetoed perfectly
		// good sheets. The per-direction art match below is the real check.
		if(isnull(sheet))
			source_frames = 1

	var/list/entry = create_output(layer, colour, is_inner, target_state, prefix)
	// Pad to the frame count before filling, so every frame has a grid to write into.
	for(var/frame_index in 2 to source_frames)
		for(var/pixel_dir in custom_accessory_dirs(dirs))
			entry["data"]["[pixel_dir]"] += list(custom_accessory_blank_frame(width, height))
	var/list/entry_delays = list()
	for(var/frame_index in 1 to source_frames)
		var/delay = islist(source_delays) ? source_delays[frame_index] : 1
		entry_delays += isnum(delay) ? clamp(round(delay), 1, CUSTOM_ACCESSORY_MAX_FRAME_DELAY) : 1
	entry["delays"] = entry_delays

	var/imported_dirs = 0
	for(var/pixel_dir in custom_accessory_dirs(dirs))
		// A one-direction sprite is effectively shown in every direction by the game.
		var/source_dir = source_dirs >= 4 ? pixel_dir : SOUTH
		var/icon/frame_one = icon(icon_file, state_name, source_dir)
		if(isnull(frame_one) || frame_one.Width() != width || frame_one.Height() != height)
			continue

		if(isnull(sheet))
			// Single frame: read it the proven way.
			var/list/grid = entry["data"]["[pixel_dir]"][1]
			for(var/y in 1 to height)
				for(var/x in 1 to width)
					grid[y][x] = custom_accessory_normalize_pixel(frame_one.GetPixel(x, height + 1 - y))
			imported_dirs++
			continue

		// Where this cell sits in the sheet: scan for the block whose frame-1 cell matches the art
		// `icon()` gave us, rather than walking the metadata. A metadata walk has to assume every
		// state shares one cell height, and `tails.dmi` mixes sizes, so the running offset drifts and
		// lands on the wrong band. Matching is self-verifying: no match means no import.
		//
		// The sheet stacks its blocks from the TOP while GetPixel counts y from the BOTTOM, so the
		// top-down row is converted at the read below.
		var/sheet_height = sheet.Height()
		var/block_row = custom_accessory_match_sheet_row(sheet, frame_one, width, height)
		if(block_row < 0)
			block_row = 0
		var/sheet_ok = TRUE
		for(var/frame_index in 1 to source_frames)
			var/x_offset = (frame_index - 1) * width
			var/list/grid = entry["data"]["[pixel_dir]"][frame_index]
			for(var/y in 1 to height)
				var/top_down_row = block_row + (y - 1)
				var/sheet_y = sheet_height - top_down_row
				for(var/x in 1 to width)
					var/pixel = custom_accessory_normalize_pixel(sheet.GetPixel(x + x_offset, sheet_y))
					// The frame 1 cell must agree with `icon()`, or the offset walk is wrong for this
					// icon and every later frame would be misaligned art.
					if(frame_index == 1)
						var/expected = custom_accessory_normalize_pixel(frame_one.GetPixel(x, height + 1 - y))
						if(pixel != expected)
							sheet_ok = FALSE
							break
					grid[y][x] = pixel
				if(!sheet_ok)
					break
			if(!sheet_ok)
				break

		if(!sheet_ok)
			// The offset walk disagreed for this direction, so its frames would be misaligned art.
			// Drop back to the single frame we know is right for EVERY direction: frame counts have to
			// agree across directions, and a mix of 1 and 10 is a document validation refuses.
			for(var/reset_dir in custom_accessory_dirs(dirs))
				var/list/grid = list()
				for(var/y in 1 to height)
					var/list/row = list()
					for(var/x in 1 to width)
						row += CUSTOM_ACCESSORY_TRANSPARENT
					grid += list(row)
				entry["data"]["[reset_dir]"] = list(grid)
			entry["delays"] = list(entry_delays[1])
			var/list/first = entry["data"]["[pixel_dir]"][1]
			for(var/y in 1 to height)
				for(var/x in 1 to width)
					first[y][x] = custom_accessory_normalize_pixel(frame_one.GetPixel(x, height + 1 - y))
			source_frames = 1
		imported_dirs++
	return imported_dirs ? 1 : 0

/// The layer name a bodypart variant's single output carries. Internal bookkeeping only - it is
/// never part of a baked state name - but validation requires one and the editor shows it.
#define CUSTOM_ACCESSORY_BODYPART_LAYER "Bodypart"

/**
 * Seed a bodypart variant from the limb it replaces.
 *
 * `donor_type` is the bodypart type whose art the player is currently showing (their own species'
 * limb, or a donor they picked in Bodypart Appearance); null means "start blank". The frame is read
 * from the same icon `get_limb_icon()` would use, under the same state name, so the editor opens on
 * exactly the sprite the player sees - which is the whole point of seeding from the current look.
 *
 * Only the `_m` state is imported: both genders bake from this one artwork (see
 * `get_gender_variants()`), so a dimorphic limb gets the same art for both until the player redraws.
 */
/datum/custom_accessory_document/proc/seed_bodypart(obj/item/bodypart/donor_type, body_zone, datum/preferences/preferences)
	if(!istext(body_zone) || !length(body_zone))
		return FALSE

	state_naming = CUSTOM_ACCESSORY_NAMING_BODYPART
	carry["body_zone"] = body_zone
	// The limb is tinted as a whole by `draw_color`, so one colour slot and luminance art.
	carry["color_src"] = USE_ONE_COLOR
	color_layer_names = list()
	has_inner = FALSE
	gender_specific = TRUE
	// `build_state_name()` ignores this for bodyparts, but `validate()` requires it to be set.
	icon_state = "custom"
	outputs = list()

	var/icon/source = null
	var/state_name = null
	if(isnull(donor_type) && !isnull(preferences))
		// "Normal" means "the bodypart I have now", so seed from the wearer's own limb rather than
		// from nothing: the point of opening the editor on your current look is that you start with
		// your current look. Their colours, and the limb type itself, decide which art that is.
		var/mob/living/carbon/human/wearer = preferences.character_preview_view?.body
		if(!istype(wearer))
			var/mob/parent = preferences.parent
			if(ishuman(parent))
				wearer = parent
		if(istype(wearer))
			var/obj/item/bodypart/own_part = wearer.get_bodypart(body_zone)
			if(!isnull(own_part))
				donor_type = own_part.type
	if(!isnull(donor_type))
		var/effective_greyscale = !!(initial(donor_type.should_draw_greyscale) && initial(donor_type.icon_greyscale))
		source = effective_greyscale ? initial(donor_type.icon_greyscale) : initial(donor_type.icon_static)
		var/donor_id = initial(donor_type.limb_id)
		state_name = initial(donor_type.is_dimorphic) ? "[donor_id]_[body_zone]_m" : "[donor_id]_[body_zone]"

	var/list/dimensions = custom_accessory_dmi_dimensions(source)
	if(isnull(dimensions) || dimensions["width"] > custom_accessories_max_canvas() || dimensions["height"] > custom_accessories_max_canvas())
		// No usable source (blank start, or art too large for the canvas): a one-tile blank canvas
		// is still a valid, openable, renderable document.
		source = null
		state_name = null

	if(isnull(source))
		width = CUSTOM_ACCESSORY_MIN_CANVAS
		height = CUSTOM_ACCESSORY_MIN_CANVAS
		dirs = 4
		create_blank_outputs()
		return length(outputs) > 0

	width = dimensions["width"]
	height = dimensions["height"]
	// A billboarded one-direction limb is drawn in every direction, so matching the source is right.
	var/list/info = custom_accessory_stock_state_info(source, state_name)
	dirs = (islist(info) && (info["dirs"] || 1) >= 4) ? 4 : 1
	var/imported = import_icon_state(source, state_name, CUSTOM_ACCESSORY_BODYPART_LAYER, null, FALSE, null)
	if(!imported)
		width = CUSTOM_ACCESSORY_MIN_CANVAS
		height = CUSTOM_ACCESSORY_MIN_CANVAS
		dirs = 4
		outputs = list()
		create_blank_outputs()
	return length(outputs) > 0

/**
 * Give a document a full blank layer set matching its seed's structure (render layers x colour
 * slots, plus the untinted inner part). Used when the stock art could not be imported, so a
 * blank variant still has the layer list the player expects instead of a single stray layer.
 */
/datum/custom_accessory_document/proc/create_blank_outputs()
	if(islist(outputs) && length(outputs))
		return TRUE

	// A bodypart variant is exactly one image, tinted as a whole: no render layers, no colour slots
	// and no inner part. Anything more would either collide on the single baked state name or be
	// silently dropped at render time.
	if(state_naming == CUSTOM_ACCESSORY_NAMING_BODYPART || state_naming == CUSTOM_ACCESSORY_NAMING_MARKING)
		create_output(CUSTOM_ACCESSORY_BODYPART_LAYER, null, FALSE, null)
		return length(outputs) > 0

	var/list/layers = carry["relevent_layers"]
	if(!islist(layers) || !length(layers))
		layers = list(EXTERNAL_ADJACENT)

	var/list/slots = list()
	for(var/slot_index in list("1", "2", "3"))
		if(islist(color_layer_names) && color_layer_names[slot_index])
			slots += color_layer_names[slot_index]
	if(!length(slots))
		slots = list(null)

	// A feature with runtime-keyed states declares them up front (e.g. `custom`/`custom_aroused`);
	// everything else bakes a single unnamed state.
	var/list/states = get_state_suffixes()
	if(!length(states))
		states = list(null)

	for(var/layer in layers)
		for(var/state in states)
			for(var/colour in slots)
				create_output(layer, colour, FALSE, state)
			if(has_inner)
				create_output(layer, null, TRUE, state)

	return length(outputs) > 0

// ---------------------------------------------------------------------------
// Body markings (increment 9c)
// ---------------------------------------------------------------------------

/**
 * Seed a body-marking variant from a stock marking.
 *
 * A marking is also a single image per direction, so this mirrors `seed_bodypart()`: read the frame
 * the renderer would draw, at the same state name, and hand it to the editor so "edit this marking"
 * starts from the marking the player is actually wearing. `marking` is a `/datum/body_marking`; a
 * null one (nothing selected) starts a blank canvas.
 *
 * Only the `_m` frame is imported, because both genders bake from one artwork - unlike a stock
 * chest marking, which ships gendered states (see `get_gender_variants()`).
 */
/datum/custom_accessory_document/proc/seed_marking(datum/body_marking/marking, body_zone)
	if(!istext(body_zone) || !length(body_zone))
		return FALSE

	state_naming = CUSTOM_ACCESSORY_NAMING_MARKING
	carry["body_zone"] = body_zone
	// A marking is multiplied by its own colour from `preferences.body_markings`, so its art is
	// authored in luminance and one colour slot is all it needs.
	carry["color_src"] = USE_ONE_COLOR
	color_layer_names = list()
	has_inner = FALSE
	gender_specific = TRUE
	icon_state = "custom"
	outputs = list()

	var/icon/source = null
	var/state_name = null
	if(!isnull(marking))
		source = marking.icon
		// The `_m` frame is the one that exists for every gendered and ungendered marking alike;
		// ungendered ones ship the bare `[icon_state]_[zone]`.
		state_name = "[marking.icon_state]_[body_zone]_m"
		if(!icon_exists(source, state_name))
			state_name = "[marking.icon_state]_[body_zone]"

	var/list/dimensions = custom_accessory_dmi_dimensions(source)
	if(isnull(dimensions) || dimensions["width"] > custom_accessories_max_canvas() || dimensions["height"] > custom_accessories_max_canvas())
		source = null
		state_name = null

	if(isnull(source))
		width = CUSTOM_ACCESSORY_MIN_CANVAS
		height = CUSTOM_ACCESSORY_MIN_CANVAS
		dirs = 4
		create_blank_outputs()
		return length(outputs) > 0

	width = dimensions["width"]
	height = dimensions["height"]
	var/list/info = custom_accessory_stock_state_info(source, state_name)
	dirs = (islist(info) && (info["dirs"] || 1) >= 4) ? 4 : 1
	var/imported = import_icon_state(source, state_name, CUSTOM_ACCESSORY_BODYPART_LAYER, null, FALSE, null)
	if(!imported)
		width = CUSTOM_ACCESSORY_MIN_CANVAS
		height = CUSTOM_ACCESSORY_MIN_CANVAS
		dirs = 4
		outputs = list()
		create_blank_outputs()
	return length(outputs) > 0
