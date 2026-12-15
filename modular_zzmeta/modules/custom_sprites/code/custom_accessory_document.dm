/**
 * The editable, serialisable source of truth for one player-authored sprite accessory.
 *
 * Two identities, on purpose:
 * - `key`          stable per-variant identity. Server-generated at creation, never changes.
 *                  This is what a character's preference points at.
 * - `content_hash` hash of everything that affects the baked pixels. Changes on every edit,
 *                  and is what the baked /icon is cached and deduped under.
 *
 * Nothing in this file touches rendering, the network, or the filesystem: it is pure data,
 * so it can be unit tested without a mob or an icon round-trip.
 *
 * Shape of one output entry (see `outputs`):
 *   list(
 *     "layer" = "ADJ",        // rendering overlay layer postfix
 *     "color" = "primary",    // colour slot, or null for single-colour / inner parts
 *     "inner" = FALSE,        // TRUE only for has_inner accessories
 *     "data"  = list("2" = list(row, row, ...), ...), // grid per direction, row = list of "#rrggbbaa"
 *   )
 */
/datum/custom_accessory_document
	/// On-disk shape version. See from_json() for migrations.
	var/version = CUSTOM_ACCESSORY_DOCUMENT_VERSION
	/// Stable per-variant identity. Server-generated, never changes once created.
	var/key
	/// Hash of everything that affects the baked pixels. See regenerate_content_hash().
	var/content_hash
	/// Owner. Libraries are per-ckey and shared across that player's character slots.
	var/ckey
	/// Which `SSaccessories.sprite_accessories` list this variant belongs to (e.g. FEATURE_EARS).
	var/feature_key
	/// Player-chosen display name. Only ever shown to its owner.
	var/name
	/// Stock accessory name this was seeded from, or null for a blank canvas.
	var/seeded_from
	/// Unix timestamps, for the library index and admin tooling.
	var/created_at
	var/updated_at

	// --- canvas -----------------------------------------------------------------
	/// Canvas dimensions. Every direction shares them.
	var/width = 32
	var/height = 32
	/// Number of directions baked: 1 (south only) or 4.
	var/dirs = 4

	// --- render metadata copied from the seed -----------------------------------
	/// The seed's `icon_state`; part of every generated state name.
	var/icon_state = ""
	/// When TRUE both the `m_` and `f_` state variants are generated.
	var/gender_specific = TRUE
	/// `sprite_datum.feature_key_override`, for icons that don't use the feature key.
	var/feature_key_override
	/// Whether an uncoloured `inner` part exists (cat/fox ears and friends).
	var/has_inner = FALSE
	/// Colour index ("1".."3") to state suffix ("primary".."tertiary"), mirroring
	/// `sprite_datum.color_layer_names`. Recomputed from OUR outputs, not inherited,
	/// so a variant can gain or lose a colour slot.
	var/list/color_layer_names = list()
	/// How generated state names are built. `mutant` is
	/// `[gender]_[prefix][inner]_[state]_[layer][_colour]`; `flat` is just `[state]`, which is what
	/// hair and facial hair use (one state per icon, colour applied to the whole sprite).
	var/state_naming = CUSTOM_ACCESSORY_NAMING_MUTANT
	/// State suffixes this variant bakes, in order. Empty means "one state named after
	/// `icon_state`" - the original behaviour, kept for every document that predates this.
	var/list/state_suffixes = list()
	/// Stock accessory metadata carried verbatim (color_src, center, dimension_x/y,
	/// em_block, uses_emissives, key, ...). Never player-editable.
	var/list/carry = list()
	/// The art. See the file header for the entry shape.
	var/list/outputs = list()

/datum/custom_accessory_document/Destroy()
	outputs = null
	carry = null
	color_layer_names = null
	state_suffixes = null
	return ..()

// ---------------------------------------------------------------------------
// Identity
// ---------------------------------------------------------------------------

/// The only parts of the document that affect what the sprite looks like. Two variants
/// with an identical render source share one baked icon, whoever owns them.
/datum/custom_accessory_document/proc/get_content_source()
	return list(
		"width" = width,
		"height" = height,
		"dirs" = dirs,
		"icon_state" = icon_state,
		"gender_specific" = gender_specific,
		"feature_key" = feature_key,
		"feature_key_override" = feature_key_override,
		"has_inner" = has_inner,
		"state_naming" = state_naming,
		"state_suffixes" = state_suffixes,
		"color_layer_names" = color_layer_names,
		"carry" = carry,
		"outputs" = outputs,
	)

/// Recompute `content_hash` from the render source. Returns the new hash.
/datum/custom_accessory_document/proc/regenerate_content_hash()
	content_hash = md5(json_encode(get_content_source()))
	return content_hash

/// Generate a fresh stable key. Call exactly once, at creation.
/datum/custom_accessory_document/proc/generate_key()
	key = md5("[ckey]-[feature_key]-[world.timeofday]-[rand(1, 999999)]-[created_at]")
	return key

// ---------------------------------------------------------------------------
// Serialisation
// ---------------------------------------------------------------------------

/// The full on-disk representation.
/datum/custom_accessory_document/proc/serialize()
	var/list/out = get_content_source()
	out["version"] = version
	out["key"] = key
	out["ckey"] = ckey
	out["content_hash"] = content_hash
	out["name"] = name
	out["seeded_from"] = seeded_from
	out["created_at"] = created_at
	out["updated_at"] = updated_at
	return out

/datum/custom_accessory_document/proc/to_json()
	return json_encode(serialize())

/// Populate from a decoded JSON tree. Returns FALSE if the shape is unusable.
/// Unknown future versions are refused rather than guessed at.
/datum/custom_accessory_document/proc/deserialize(list/data)
	if(!islist(data))
		return FALSE

	var/loaded_version = data["version"] || 1
	if(!isnum(loaded_version) || loaded_version > CUSTOM_ACCESSORY_DOCUMENT_VERSION)
		return FALSE
	version = loaded_version
	// No migrations yet. Each future bump adds a step here, in order, from `version`.

	key = data["key"]
	ckey = data["ckey"]
	content_hash = data["content_hash"]
	feature_key = data["feature_key"]
	name = data["name"]
	seeded_from = data["seeded_from"]
	created_at = data["created_at"]
	updated_at = data["updated_at"]

	width = data["width"] || 32
	height = data["height"] || 32
	dirs = data["dirs"] || 4
	icon_state = data["icon_state"] || ""
	// Repair documents written by the old blank-canvas path, which had no icon state and so
	// could never validate or be opened. The state name only has to match our own baked icon.
	if(!istext(icon_state) || !length(icon_state))
		icon_state = "custom"
	gender_specific = !!data["gender_specific"]
	feature_key_override = data["feature_key_override"]
	has_inner = !!data["has_inner"]
	state_suffixes = islist(data["state_suffixes"]) ? data["state_suffixes"] : list()
	// Accept every known style by name. This used to be a two-way ternary against FLAT, so a third
	// style silently loaded as MUTANT: the document then baked different state names than the
	// renderer asked for, and the limb rendered as a blank icon (found via bodyparts, which bake
	// `head_m` and were loaded back as `m_bodypart_head_custom_Bodypart`).
	state_naming = (data["state_naming"] in custom_accessory_known_state_namings()) ? data["state_naming"] : CUSTOM_ACCESSORY_NAMING_MUTANT
	color_layer_names = islist(data["color_layer_names"]) ? data["color_layer_names"] : list()
	carry = islist(data["carry"]) ? data["carry"] : list()
	outputs = islist(data["outputs"]) ? data["outputs"] : list()
	return TRUE

/datum/custom_accessory_document/proc/from_json(text)
	if(!istext(text) || !length(text))
		return FALSE
	var/decoded
	// A corrupt document is a data problem, not a code bug, so it must not raise a runtime:
	// returning FALSE is the contract and the caller decides how to report it. json_decode
	// raises on malformed input instead of returning null, hence the guard.
	try
		decoded = json_decode(text)
	catch
		return FALSE
	return deserialize(decoded)

// ---------------------------------------------------------------------------
// Validation
// ---------------------------------------------------------------------------

/// Whether `colour` is a valid slot suffix that this document actually declares.
/datum/custom_accessory_document/proc/has_colour_slot(colour)
	if(!islist(color_layer_names) || !custom_accessory_is_colour_slot(colour))
		return FALSE
	for(var/slot_index in color_layer_names)
		if(color_layer_names[slot_index] == colour)
			return TRUE
	return FALSE

/// Returns a list of human-readable problems. Empty list means valid.
/// This is the gate every save and every bake must pass; it is deliberately
/// defensive because every field can arrive from a TGUI payload.
/datum/custom_accessory_document/proc/validate()
	. = list()

	if(!istext(feature_key) || !length(feature_key))
		. += "missing feature key"
	if(!istext(icon_state) || !length(icon_state))
		. += "missing icon state"
	if(!istext(name) || !length(name))
		. += "missing name"
	else if(length(name) > CUSTOM_ACCESSORY_MAX_NAME_LENGTH)
		. += "name is longer than [CUSTOM_ACCESSORY_MAX_NAME_LENGTH] characters"

	var/canvas_limit = custom_accessories_max_canvas()
	if(!isnum(width) || !isnum(height) || width < 1 || height < 1)
		. += "invalid canvas size"
	else if(width > canvas_limit || height > canvas_limit)
		. += "canvas is larger than the [canvas_limit]px limit"

	if(dirs != 1 && dirs != 4)
		. += "invalid direction count (must be 1 or 4)"

	// A style we do not recognise would be baked under the wrong state names, which renders as a
	// blank sprite rather than as an error - so refuse it here, where it can still be reported.
	if(!(state_naming in custom_accessory_known_state_namings()))
		. += "unknown state naming '[state_naming]'"

	if(!islist(color_layer_names))
		. += "invalid colour slot list"
	else
		for(var/slot_index in color_layer_names)
			if(!(slot_index in list("1", "2", "3")))
				. += "invalid colour slot index '[slot_index]'"
			if(!custom_accessory_is_colour_slot(color_layer_names[slot_index]))
				. += "invalid colour slot name '[color_layer_names[slot_index]]'"

	if(!islist(outputs) || !length(outputs))
		. += "no layers"
		return .
	if(length(outputs) > CUSTOM_ACCESSORY_MAX_LAYERS)
		. += "too many layers (max [CUSTOM_ACCESSORY_MAX_LAYERS])"
		return .

	var/start_size = length(.)
	var/list/seen = list()
	for(var/list/entry as anything in outputs)
		if(!islist(entry))
			. += "malformed layer entry"
			continue

		var/layer = entry["layer"]
		var/colour = entry["color"]
		var/is_inner = !!entry["inner"]
		// Two states of the same part are legitimately identical apart from the state suffix.
		// The state prefix belongs in the identity too: a tail's wag set is the same layer/colour/
		// state as its resting set, distinguished only by the prefix, so leaving it out reported the
		// wag layers as duplicates and refused to bake them.
		var/identity = "[layer]|[colour]|[is_inner]|[entry["state"]]|[entry["prefix"]]"

		if(!istext(layer) || !length(layer))
			. += "layer with a missing name"
			continue
		if(seen[identity])
			. += "duplicate layer '[identity]'"
			continue
		seen[identity] = TRUE

		if(is_inner && !has_inner)
			. += "layer '[identity]' is an inner part but the accessory has no inner part"
		if(is_inner && !isnull(colour))
			. += "layer '[identity]' is an inner part and must not be tinted"
		else if(!isnull(entry["state"]) && !custom_accessory_is_state_suffix(entry["state"]))
			. += "invalid state suffix '[entry["state"]]'"
		else if(!isnull(colour) && !has_colour_slot(colour))
			. += "layer '[identity]' uses colour slot '[colour]' which is not declared"

		var/list/grid = entry["data"]
		if(!islist(grid))
			. += "layer '[identity]' has no pixel data"
			continue

		// Frame arrays must agree across directions, or the bake would silently pad.
		var/frame_count = 0
		for(var/pixel_dir in custom_accessory_dirs(dirs))
			var/list/dir_frames = grid["[pixel_dir]"]
			if(!islist(dir_frames))
				. += "layer '[identity]' is missing direction [dir2text(pixel_dir)]"
				continue
			if(!length(dir_frames))
				. += "layer '[identity]' direction [dir2text(pixel_dir)] has no frames"
				continue
			if(!frame_count)
				frame_count = length(dir_frames)
			else if(length(dir_frames) != frame_count)
				. += "layer '[identity]' direction [dir2text(pixel_dir)] has [length(dir_frames)] frames, expected [frame_count]"
		if(frame_count > CUSTOM_ACCESSORY_MAX_FRAMES)
			. += "layer '[identity]' has [frame_count] frames, max [CUSTOM_ACCESSORY_MAX_FRAMES]"
		var/list/delays = entry["delays"]
		if(!islist(delays) || length(delays) != frame_count)
			. += "layer '[identity]' needs [frame_count] frame delay(s)"
		else
			for(var/delay in delays)
				if(!isnum(delay) || delay < 1 || delay > CUSTOM_ACCESSORY_MAX_FRAME_DELAY)
					. += "layer '[identity]' has an invalid frame delay '[delay]'"
					break

		for(var/pixel_dir in custom_accessory_dirs(dirs))
			var/direction_text = dir2text(pixel_dir)
			for(var/frame_index in 1 to length(grid["[pixel_dir]"] || list()))
				var/list/frame = grid["[pixel_dir]"][frame_index]
				if(!islist(frame))
					. += "layer '[identity]' direction [direction_text] frame [frame_index] is missing"
					continue
				if(length(frame) != height)
					. += "layer '[identity]' direction [direction_text] frame [frame_index] has [length(frame)] rows, expected [height]"
					continue
				for(var/row_index in 1 to height)
					var/list/row = frame[row_index]
					if(!islist(row) || length(row) != width)
						. += "layer '[identity]' direction [direction_text] frame [frame_index] row [row_index] is the wrong width"
						break
					var/bad_pixel = FALSE
					for(var/pixel in row)
						if(!custom_accessory_valid_pixel(pixel))
							. += "layer '[identity]' direction [direction_text] frame [frame_index] row [row_index] has an invalid pixel"
							bad_pixel = TRUE
							break
					if(bad_pixel)
						break

	// Bail out of detail reporting once it is clearly broken; the caller only needs
	// "is this usable" plus a sample of why not.
	if(length(.) - start_size > 12)
		. += "..."
		return .
	return .

// ---------------------------------------------------------------------------
// State name plan
// ---------------------------------------------------------------------------

/// `feature_key_override || feature_key`, matching get_feature_key_for_overlay().
/datum/custom_accessory_document/proc/get_icon_prefix()
	return feature_key_override || feature_key

/**
 * Feature-key prefixes the art is baked under.
 *
 * A tail's wag is not a frame and not a different accessory: `get_base_icon_state()` flips the
 * *feature key* the state name is built from, so stock art ships both `m_tail_shark_BEHIND_primary`
 * and `m_waggingtail_shark_BEHIND_primary` in the same DMI. Baking our artwork under both prefixes
 * therefore makes a player-authored tail wag with no extra render path at all - the overlay asks for
 * the `waggingtail` set and finds it.
 *
 * The wag set is currently a copy of the resting art (a static wag rather than a missing sprite);
 * authoring separate wag art is a later axis on top of this.
 */
/// How many times a multi-frame state repeats. 0 means "no hint", which is BYOND's default.
/datum/custom_accessory_document/proc/get_loop_count()
	var/value = carry["loop_count"]
	return isnum(value) ? clamp(round(value), 0, 100) : 0

/// Whether the animation plays forward then back (the ping-pong flag, `rewind` in the DMI).
/datum/custom_accessory_document/proc/get_rewind()
	return carry["rewind"] ? TRUE : FALSE

/datum/custom_accessory_document/proc/get_state_prefixes()
	if(feature_key == "tail")
		return list(get_icon_prefix(), "waggingtail")
	return list(get_icon_prefix())

/// Which gender state variants get baked. Mirrors `build_icon_state_bubber()`.
/datum/custom_accessory_document/proc/get_gender_variants()
	// A bodypart is drawn by `get_limb_icon()` with the gender the limb reports, and a limb can become
	// dimorphic (or stop being) when a donor reskin changes `is_dimorphic`. Baking both costs one
	// more state and means the renderer never asks for a state that isn't there - the same reasoning
	// as genital variants baking both prefixes.
	if(state_naming == CUSTOM_ACCESSORY_NAMING_BODYPART || state_naming == CUSTOM_ACCESSORY_NAMING_MARKING)
		return list("m", "f")
	return gender_specific ? list("m", "f") : list("m")

/**
 * The exact icon_state one output entry bakes to, matching
 * `build_icon_state_bubber(gender, layer_index, color_layer, feature_key_suffix)`:
 *
 *   [gender]_[prefix][inner]_[icon_state]_[layer][_color]
 *
 * Note `inner` attaches to the *prefix*, never to the layer.
 */
/datum/custom_accessory_document/proc/build_state_name(gender, list/entry, prefix = null)
	var/inner_part = entry["inner"] ? "inner" : ""
	var/layer = entry["layer"]
	var/colour = entry["color"]
	// A state suffix replaces `icon_state` for features whose states are not keyed by it (genital
	// variants bake `custom` / `custom_aroused` so one artwork covers every runtime size).
	var/stem_state = istext(entry["state"]) ? entry["state"] : icon_state
	// Hair-family art is addressed by one state name per icon; the layer and colour are the
	// sprite's, not part of the name.
	if(state_naming == CUSTOM_ACCESSORY_NAMING_FLAT)
		return stem_state
	// A bodypart is one image per gender, tinted as a whole, so its state carries neither the
	// layer, the colour slot nor the feature key: `get_limb_icon()` asks for exactly this name.
	// `carry["body_zone"]` is the BODY_ZONE_* the variant was authored for, set when seeded.
	// A marking uses the identical plan for the identical reason: one image per gender, drawn by
	// `get_limb_icon()`'s marking loop with `[zone]_[gender]` as the state.
	if(state_naming == CUSTOM_ACCESSORY_NAMING_BODYPART || state_naming == CUSTOM_ACCESSORY_NAMING_MARKING)
		return "[carry["body_zone"]]_[gender]"
	var/use_prefix = istext(entry["prefix"]) ? entry["prefix"] : (isnull(prefix) ? get_icon_prefix() : prefix)
	var/stem = "[gender]_[use_prefix][inner_part]_[stem_state]_[layer]"
	if(!isnull(colour))
		stem += "_[colour]"
	return stem

/// Every state name the renderer will ask this document for. The bake validator
/// compares the produced icon against this, and nothing is swapped in unless they match.
/datum/custom_accessory_document/proc/get_expected_state_names()
	. = list()
	if(!islist(outputs))
		return .
	for(var/gender in get_gender_variants())
		for(var/list/entry as anything in outputs)
			if(!islist(entry))
				continue
			. += build_state_name(gender, entry)
	return .

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Find the output entry for a layer/colour/inner triple, or null.
/datum/custom_accessory_document/proc/find_output(layer, colour, is_inner = FALSE, state = null, prefix = null)
	if(!islist(outputs))
		return null
	for(var/list/entry as anything in outputs)
		if(entry["layer"] != layer)
			continue
		if(!!entry["inner"] != !!is_inner)
			continue
		if(isnull(colour) ? !isnull(entry["color"]) : entry["color"] != colour)
			continue
		if(isnull(state) ? istext(entry["state"]) : entry["state"] != state)
			continue
		// The state prefix is part of an output's identity too. Leaving it out made the wag set
		// collide with the resting set: the wag import matched the resting entry and overwrote its
		// art instead of creating a second layer, so only the resting set ever existed.
		if(isnull(prefix) ? istext(entry["prefix"]) : entry["prefix"] != prefix)
			continue
		return entry
	return null

/// Add (or fetch) the output entry for a layer/colour/inner triple, sized to this
/// document and filled with a fully transparent grid.
/datum/custom_accessory_document/proc/create_output(layer, colour, is_inner = FALSE, state = null, prefix = null)
	var/list/existing = find_output(layer, colour, is_inner, state, prefix)
	if(existing)
		return existing
	var/list/entry = list(
		"layer" = layer,
		"color" = colour,
		"inner" = is_inner ? TRUE : FALSE,
		"state" = state,
		// Which feature-key token this output's states are named with. Null means the document's own
		// (`get_icon_prefix()`); a tail's wag set sets it to "waggingtail", which is how the game
		// addresses wagging art. Because it lives on the output, the wag set is just more layers:
		// seeded, painted, validated and baked through exactly the same path as the rest.
		"prefix" = prefix,
		"data" = list(),
	)
	for(var/pixel_dir in custom_accessory_dirs(dirs))
		var/list/frame = list()
		for(var/y in 1 to height)
			var/list/row = list()
			for(var/x in 1 to width)
				row += CUSTOM_ACCESSORY_TRANSPARENT
			frame += list(row)
		// One frame to start with: `data[dir]` is the list of frame grids for that direction, so
		// frame 1 is the resting pose and anything after it animates.
		entry["data"]["[pixel_dir]"] = list(frame)
	// Per-frame delays in DMI tenths of a second, one entry per frame.
	entry["delays"] = list(1)
	if(!islist(outputs))
		outputs = list()
	outputs += list(entry)
	return entry

/// Whether this document is authored in luminance and tinted by the player's colour.
/datum/custom_accessory_document/proc/is_greyscale()
	var/color_src = carry["color_src"]
	return color_src == USE_ONE_COLOR || color_src == USE_MATRIXED_COLORS

/**
 * Whether this variant may switch between tinted and untinted art.
 *
 * The feature decides, not the player: only modes the feature's stock accessories use are
 * offered. A matrixed part is additionally held to tinted, because untinted would collapse all
 * of its colour slots onto the limb colour - that looks broken rather than custom.
 */
/datum/custom_accessory_document/proc/can_switch_color_space()
	var/list/spaces = custom_accessory_feature_color_spaces(feature_key)
	if(!spaces["tinted"] || !spaces["untinted"])
		return FALSE
	if(is_greyscale() && length(color_layer_names) > 1)
		return FALSE
	return TRUE

/// Force this variant into a colour space its feature actually supports. Used when creating,
/// where the borrowed seed (often the feature's blank placeholder) may disagree.
/datum/custom_accessory_document/proc/clamp_color_space_to_feature()
	var/list/spaces = custom_accessory_feature_color_spaces(feature_key)
	if(is_greyscale() && !spaces["tinted"])
		carry["color_src"] = null
	else if(!is_greyscale() && !spaces["untinted"])
		// Keep per-slot addressing: a matrixed part with a single slot still bakes `_primary`
		// states, and demoting it to USE_ONE_COLOR would ask for unsuffixed states that don't
		// exist.
		carry["color_src"] = uses_colour_slots() ? USE_MATRIXED_COLORS : USE_ONE_COLOR
	return TRUE

/**
 * Switch between a tinted (greyscale artwork) and an untinted (full-colour artwork) part.
 *
 * Going greyscale flattens every pixel to its luminance, because the renderer multiplies the
 * art by the player's colour - half-coloured art would come out muddy. Going the other way
 * leaves the (now grey) art alone; the player is then free to paint in colour.
 *
 * Matrixed parts keep their colour slots and become USE_MATRIXED_COLORS, single-slot parts
 * become USE_ONE_COLOR (which the renderer tints with the primary colour).
 */
/datum/custom_accessory_document/proc/set_greyscale(greyscale)
	if(is_greyscale() == !!greyscale)
		return FALSE
	if(greyscale)
		carry["color_src"] = uses_colour_slots() ? USE_MATRIXED_COLORS : USE_ONE_COLOR
		convert_outputs_to_greyscale()
	else
		carry["color_src"] = null
	regenerate_content_hash()
	return TRUE

/datum/custom_accessory_document/proc/convert_outputs_to_greyscale()
	if(!islist(outputs))
		return FALSE
	for(var/list/entry as anything in outputs)
		for(var/pixel_dir in custom_accessory_dirs(dirs))
			for(var/list/frame as anything in entry["data"]["[pixel_dir]"])
				if(!islist(frame))
					continue
				for(var/y in 1 to length(frame))
					var/list/row = frame[y]
					for(var/x in 1 to length(row))
						row[x] = custom_accessory_greyscale_pixel(row[x])
	return TRUE

/// Luminance of a #rrggbbaa pixel, alpha preserved. Invalid pixels pass through untouched.
/proc/custom_accessory_greyscale_pixel(pixel)
	if(!custom_accessory_valid_pixel(pixel))
		return pixel
	var/red = hex2num(copytext(pixel, 2, 4))
	var/green = hex2num(copytext(pixel, 4, 6))
	var/blue = hex2num(copytext(pixel, 6, 8))
	var/alpha = copytext(pixel, 8, 10)
	var/luma = round(0.299 * red + 0.587 * green + 0.114 * blue)
	return "#[num2hex(luma, 2)][num2hex(luma, 2)][num2hex(luma, 2)][alpha]"

/// The stock accessory subtype this variant was seeded from, as a typepath, or null.
/datum/custom_accessory_document/proc/get_seed_type()
	var/seed_path = carry["seed_type_path"]
	if(istext(seed_path) && length(seed_path))
		var/seed_type = text2path(seed_path)
		if(ispath(seed_type, /datum/sprite_accessory))
			return seed_type

	// Older or blank-path documents may not have recorded the seed's type. Fall back to the
	// stock accessory they were named after, and finally to the base type: rendering something
	// plain is always better than the part vanishing from the character.
	if(istext(seeded_from))
		var/list/feature_list = SSaccessories.sprite_accessories[feature_key]
		var/datum/sprite_accessory/stock = islist(feature_list) ? feature_list[seeded_from] : null
		if(istype(stock))
			return stock.type

	// Fall back to the base type the render path expects. A hair overlay calls
	// `getCachedIcon()`, which only exists on `/datum/sprite_accessory/hair`, so instantiating the
	// generic base made rendering runtime rather than draw.
	if(get_custom_accessory_state_naming(feature_key) == CUSTOM_ACCESSORY_NAMING_FLAT)
		if(feature_key == "facial_hair")
			return /datum/sprite_accessory/facial_hair
		return /datum/sprite_accessory/hair
	return /datum/sprite_accessory

/// Colour slots that at least one output actually uses, in index order. This is the
/// "recompute from our own art" rule: a variant can gain or lose a colour slot, and an
/// inherited stock list would leave it rendering a state that doesn't exist.
/datum/custom_accessory_document/proc/get_declared_color_layer_names()
	. = list()
	if(!islist(color_layer_names) || !islist(outputs))
		return .
	for(var/slot_index in list("1", "2", "3"))
		var/slot_name = color_layer_names[slot_index]
		if(!slot_name)
			continue
		for(var/list/entry as anything in outputs)
			if(entry["color"] == slot_name)
				.[slot_index] = slot_name
				break
	return .

/// The state suffixes this variant bakes, in a stable order. Empty means "one state, named after
/// `icon_state`" - every variant that predates the state axis, and every feature whose states are
/// not runtime-keyed.
/datum/custom_accessory_document/proc/get_state_suffixes()
	. = list()
	if(islist(state_suffixes) && length(state_suffixes))
		var/declared = 0
		for(var/state in state_suffixes)
			if(custom_accessory_is_state_suffix(state))
				. += state
				declared++
		if(declared)
			return .
	var/list/seen = list()
	if(islist(outputs))
		for(var/list/entry as anything in outputs)
			var/state = entry["state"]
			if(!istext(state) || !length(state) || (state in seen))
				continue
			seen += state
			. += state
	return .

/// How many distinct states this variant bakes (at least one).
/datum/custom_accessory_document/proc/get_state_count()
	return max(1, length(get_state_suffixes()))

/// Whether the player may edit more than one state for this variant.
/datum/custom_accessory_document/proc/has_multiple_states()
	return length(get_state_suffixes()) > 1

/// How many colour slots this variant actually uses, recomputed from its own art.
/datum/custom_accessory_document/proc/get_colour_slot_count()
	return length(get_declared_color_layer_names())

/// Whether this variant addresses its art per colour slot (`_primary`/`_secondary`/
/// `_tertiary` states) rather than as one unsuffixed state tinted as a whole.
/datum/custom_accessory_document/proc/uses_colour_slots()
	return get_colour_slot_count() > 0

/**
 * Whether the player may change how many colour slots this variant uses.
 *
 * Only matrixed parts qualify: a one-colour part bakes a single unsuffixed state, so "more
 * colours" would mean re-addressing every state, which is a different part rather than a tweak.
 */
/datum/custom_accessory_document/proc/can_change_colour_slot_count()
	return is_greyscale() && carry["color_src"] == USE_MATRIXED_COLORS

/// The render layers this variant bakes, in document order.
/datum/custom_accessory_document/proc/get_render_layers()
	. = list()
	if(islist(outputs))
		for(var/list/entry as anything in outputs)
			if(entry["inner"] || (entry["layer"] in .))
				continue
			. += entry["layer"]
	if(length(.))
		return .
	var/list/layers = carry["relevent_layers"]
	return islist(layers) && length(layers) ? LAZYCOPY(layers) : list(EXTERNAL_ADJACENT)

/// Whether any pixel of one output entry is painted.
/datum/custom_accessory_document/proc/output_has_art(list/entry)
	if(!islist(entry) || !islist(entry["data"]))
		return FALSE
	for(var/pixel_dir in custom_accessory_dirs(dirs))
		for(var/list/frame as anything in entry["data"]["[pixel_dir]"])
			if(!islist(frame))
				continue
			for(var/y in 1 to length(frame))
				var/list/row = frame[y]
				for(var/x in 1 to length(row))
					if(row[x] != CUSTOM_ACCESSORY_TRANSPARENT)
						return TRUE
	return FALSE

/// Whether anything at all has been painted on this variant.
/datum/custom_accessory_document/proc/has_any_art()
	if(!islist(outputs))
		return FALSE
	for(var/list/entry as anything in outputs)
		if(output_has_art(entry))
			return TRUE
	return FALSE

/// Whether dropping the slots above `count` would discard painted art.
/datum/custom_accessory_document/proc/colour_slots_have_art(count)
	if(!islist(outputs))
		return FALSE
	var/list/keep = list()
	for(var/index in 1 to count)
		keep += GLOB.custom_accessory_color_slots[index]
	for(var/list/entry as anything in outputs)
		if(isnull(entry["color"]) || (entry["color"] in keep))
			continue
		if(output_has_art(entry))
			return TRUE
	return FALSE

/**
 * Change how many colour slots this variant uses (1..3).
 *
 * Slots are positional, not free-form: the renderer walks `color_layer_names` and hands out
 * tri-colour entries in order, so a variant cannot use "secondary" without "primary". Hence
 * only a prefix is meaningful, and "3 colours" is the only way to reach the third tint.
 *
 * Removing a slot that still has art is refused rather than silently deleting the player's
 * pixels; the caller reports that.
 */
/datum/custom_accessory_document/proc/set_colour_slot_count(count)
	if(!can_change_colour_slot_count())
		return FALSE
	count = clamp(round(count), 1, length(GLOB.custom_accessory_color_slots))
	if(count == get_colour_slot_count())
		return FALSE
	if(colour_slots_have_art(count))
		return FALSE

	var/list/keep = list()
	for(var/index in 1 to count)
		keep += GLOB.custom_accessory_color_slots[index]

	var/list/kept_outputs = list()
	for(var/list/entry as anything in outputs)
		// The uncoloured inner part exists regardless of how many colours the rest uses.
		if(entry["inner"])
			kept_outputs += list(entry)
			continue
		// Uncoloured art belongs to one-colour parts; a matrixed part never requests those
		// states, so keeping them would only bake dead entries.
		if(isnull(entry["color"]))
			continue
		if(!(entry["color"] in keep))
			continue
		kept_outputs += list(entry)
	outputs = kept_outputs

	var/list/slots = list()
	for(var/index in 1 to count)
		slots["[index]"] = GLOB.custom_accessory_color_slots[index]
	color_layer_names = slots

	// An added slot needs a surface for EVERY render layer, or the bake omits states the
	// renderer asks for and the whole variant stops drawing.
	var/list/states = get_state_suffixes()
	if(!length(states))
		states = list(null)
	for(var/layer in get_render_layers())
		for(var/index in 1 to count)
			for(var/state in states)
				create_output(layer, GLOB.custom_accessory_color_slots[index], FALSE, state)

	regenerate_content_hash()
	return TRUE

/**
 * Resize the canvas, keeping the pixels that still fit.
 *
 * Anchored **bottom-left**, because that is where BYOND starts drawing an icon: only the
 * bottom-left 32x32 overlaps the character's tile, and everything else overflows up and to the
 * right. Growing therefore adds empty space at the top and right, and shrinking crops from
 * there, so art keeps the position it renders at. Nothing is rescaled or recentred - a resampled
 * sprite would silently distort the player's art.
 */
/datum/custom_accessory_document/proc/resize_canvas(new_width, new_height)
	new_width = clamp(round(new_width), CUSTOM_ACCESSORY_MIN_CANVAS, custom_accessories_max_canvas())
	new_height = clamp(round(new_height), CUSTOM_ACCESSORY_MIN_CANVAS, custom_accessories_max_canvas())
	if(new_width == width && new_height == height)
		return FALSE

	var/old_width = width
	var/old_height = height
	// Row 1 is the top of the grid, so growing means shifting existing art down the array.
	var/y_offset = new_height - old_height

	// Rebuild rather than mutate in place: the frames change shape, so the old grids cannot be
	// trimmed down to the new dimensions safely.
	var/list/resized = list()
	if(islist(outputs))
		for(var/list/entry as anything in outputs)
			var/list/entry_data = list()
			for(var/pixel_dir in custom_accessory_dirs(dirs))
				// Every frame is resized identically, so an animation keeps its alignment.
				var/list/new_frames = list()
				for(var/list/old_frame as anything in entry["data"]["[pixel_dir]"])
					var/list/new_frame = list()
					for(var/y in 1 to new_height)
						var/list/new_row = list()
						var/old_y = y - y_offset
						var/list/old_row = (islist(old_frame) && old_y >= 1 && old_y <= old_height) ? old_frame[old_y] : null
						for(var/x in 1 to new_width)
							var/pixel = CUSTOM_ACCESSORY_TRANSPARENT
							if(islist(old_row) && x <= old_width)
								pixel = old_row[x] || CUSTOM_ACCESSORY_TRANSPARENT
							new_row += pixel
						new_frame += list(new_row)
					new_frames += list(new_frame)
				entry_data["[pixel_dir]"] = new_frames
			resized += list(list(
				"layer" = entry["layer"],
				"color" = entry["color"],
				"inner" = entry["inner"],
				"state" = entry["state"],
				"data" = entry_data,
				"delays" = islist(entry["delays"]) ? LAZYCOPY(entry["delays"]) : list(1),
			))
	outputs = resized
	width = new_width
	height = new_height

	// These drive how the game centres a wide/tall part. Follow the canvas when they were just
	// the canvas size; leave an explicitly wider part (a taur tail, say) as its subtype set it.
	if(carry["dimension_x"] == old_width)
		carry["dimension_x"] = new_width
	if(carry["dimension_y"] == old_height)
		carry["dimension_y"] = new_height

	regenerate_content_hash()
	return TRUE

/// Give a structurally-empty tinted variant one colour slot. A blank import borrows the
/// feature's placeholder, which normally has no colour states of its own - that leaves a
/// document that declares no slots and therefore renders nothing.
/datum/custom_accessory_document/proc/ensure_colour_slots()
	if(get_colour_slot_count())
		return FALSE
	if(!can_change_colour_slot_count())
		return FALSE
	if(colour_slots_have_art(1))
		return FALSE
	return set_colour_slot_count(1)

/// Copy the non-visual metadata a custom variant inherits from the accessory it was
/// seeded from. Deliberately explicit: anything not listed here is either baked art or
/// deliberately reset (the MOD overlay hook).
/datum/custom_accessory_document/proc/carry_metadata_from(datum/sprite_accessory/seed)
	if(!istype(seed))
		return FALSE
	feature_key = seed.key || feature_key
	icon_state = seed.icon_state || ""
	gender_specific = !!seed.gender_specific
	feature_key_override = seed.feature_key_override
	has_inner = !!seed.has_inner
	carry = list(
		// Stored as text so it survives JSON and lets us re-instantiate the exact subtype
		// after a restart. The subtype (not a bare /datum/sprite_accessory) is what carries
		// is_hidden(), mod overlay hooks, special dimensions and anything else type-specific.
		"seed_type_path" = "[seed.type]",
		"color_src" = seed.color_src,
		"center" = seed.center,
		"dimension_x" = seed.dimension_x,
		"dimension_y" = seed.dimension_y,
		"em_block" = seed.em_block,
		"uses_emissives" = seed.uses_emissives,
		"key" = seed.key,
		// Kept so a blank variant can still expose the accessory's real layer structure.
		"relevent_layers" = LAZYCOPY(seed.relevent_layers) || list(),
		// Hair-family art sits above the sprite's visual bounds, and only the types that declare
		// `y_offset` carry one. Reading it through vars[] unconditionally raised
		// "undefined variable ... /var/y_offset" for every accessory that does not declare it -
		// which today is all of them, so seeding any variant at all threw (seen first with ears,
		// which have nothing to do with the offset). Guard it the same way the registry does when
		// it applies the value back.
		"y_offset" = ("y_offset" in seed.vars) ? seed.vars["y_offset"] : null,
		"default_color" = seed.default_color,
		"always_color_customizable" = seed.always_color_customizable,
		"special_x_dimension" = seed.special_x_dimension,
		// Forced off: a custom variant must never try to fetch a MODsuit overlay.
		"use_custom_mod_icon" = FALSE,
	)
	return TRUE
