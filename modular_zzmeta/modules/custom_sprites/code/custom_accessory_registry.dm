/**
 * Baked-icon registry and resolver.
 *
 * A document's art is baked into a single multi-state, multi-direction /icon and cached by
 * `content_hash`. BYOND cannot write a DMI to disk, so the bake happens in memory and is
 * rebuilt lazily after a restart; the JSON document remains the only thing on disk.
 *
 * Because the cache is keyed by content, two players with identical art share one icon and
 * one accessory datum - exactly like the stock sprite-accessory singletons.
 *
 * The render paths never touch this directly. They read `sprite_accessory.custom_baked_icon`
 * and `sprite_accessory.color_layer_names`, both stamped here.
 */

/// How many baked icons to keep resident. Icons are a few KB each; documents are not cached.
#define CUSTOM_ACCESSORY_ICON_CACHE_LIMIT 512

/// Stamped onto player-authored accessory instances only. Re-opening the type here keeps the
/// render paths free of any `istype(..., /datum/sprite_accessory/custom)` branching.
/datum/sprite_accessory
	/// The baked art to draw instead of `icon`. Null on stock accessories.
	var/icon/custom_baked_icon
	/// `content_hash` of the document this was built from, for cache keys. Null on stock ones.
	var/custom_source_hash
	/// State suffixes this variant bakes, in order (`custom`, `custom_aroused`, ...). Empty when
	/// the variant uses a single state named after its `icon_state`.
	var/list/custom_state_suffixes

GLOBAL_DATUM_INIT(custom_accessory_registry, /datum/custom_accessory_registry, new)

/datum/custom_accessory_registry
	/// content_hash -> list("icon" = /icon, "accessory" = /datum/sprite_accessory)
	var/list/cache = list()
	/// Insertion order, for bounded eviction.
	var/list/order = list()
	/// "WxHxD" -> fully transparent icon of that shape, used as the Insert accumulator.
	var/list/blank_bases = list()
	/// Temp file counter.
	var/tmp_counter = 0

/// Resolve a stored selection value into a ready-to-render accessory.
///
/// `feature_key` is the `SSaccessories.sprite_accessories` list the variant belongs to, and
/// is checked against the library entry: a key can only ever be used for the feature it was
/// authored for. Returns null for anything unusable (missing, wiped, invalid, corrupt), and
/// every caller must fall back to that feature's stock default in that case.
/proc/resolve_custom_accessory(ckey, feature_key, key)
	if(!custom_accessories_enabled())
		return null
	if(!istext(key) || !findtext(key, GLOB.custom_accessory_key_regex))
		return null

	var/datum/custom_accessory_library/library = get_custom_accessory_library(ckey)
	if(isnull(library))
		return null
	var/list/entry = library.get_entry(key)
	if(isnull(entry) || entry["feature_key"] != feature_key)
		return null

	var/datum/custom_accessory_document/document = library.fetch_document(key)
	if(isnull(document))
		return null
	var/resolved = GLOB.custom_accessory_registry.resolve(document)
	// An open editor OWNS its document. `fetch_document` hands back the editor's in-memory
	// document while a session is open, so freeing it here would leave the session pointing at
	// a hollowed-out object (Destroy nulls outputs/carry/color_layer_names) and break every
	// later edit, refresh and apply. Anything we loaded ourselves can still go.
	if(document != library.open_document)
		qdel(document)
	return resolved

// ---------------------------------------------------------------------------
// Cache
// ---------------------------------------------------------------------------

/// Return the cached (icon, accessory) pair for a document, baking it if needed.
/datum/custom_accessory_registry/proc/resolve(datum/custom_accessory_document/document)
	if(!istype(document))
		return null

	var/hash = document.content_hash
	if(!istext(hash) || !length(hash))
		hash = document.regenerate_content_hash()
	document.content_hash = hash

	var/list/cached = cache[hash]
	if(islist(cached))
		return cached["accessory"]

	var/icon/baked = bake(document)
	if(isnull(baked))
		return null
	var/datum/sprite_accessory/accessory = make_accessory(document, baked)
	if(isnull(accessory))
		return null

	cache[hash] = list("icon" = baked, "accessory" = accessory)
	order += hash
	trim()
	return accessory

/// Evict oldest-first once the cache is over its limit. Baked icons are cheap to rebuild.
/datum/custom_accessory_registry/proc/trim()
	while(length(order) > CUSTOM_ACCESSORY_ICON_CACHE_LIMIT)
		var/oldest = order[1]
		order.Cut(1, 2)
		cache -= oldest

/// Drop one hash, e.g. after an admin wipe. Live mobs re-resolve on their next update.
/datum/custom_accessory_registry/proc/forget(hash)
	cache -= hash
	order -= hash

// ---------------------------------------------------------------------------
// Baking
// ---------------------------------------------------------------------------

/// Bake a document into a multi-state, multi-direction /icon, or null if anything is off.
/// Nothing is returned unless every state the renderer can ask for is present.
/datum/custom_accessory_registry/proc/bake(datum/custom_accessory_document/document)
	if(length(document.validate()))
		return null

	var/icon/accumulator = get_blank_base(document.width, document.height, document.dirs)
	if(isnull(accumulator))
		return null
	var/icon/out = new(accumulator)

	for(var/gender in document.get_gender_variants())
		for(var/list/entry as anything in document.outputs)
			// Flattened FRAME-major / dir-minor: every direction of frame 1, then every direction of
			// frame 2, and so on. This is the order BYOND reads DMI cells in. Laying it out
			// dir-major instead (all frames of South, then all of North) put South's second frame
			// where North belongs - the preview showed East's art while facing South.
			var/list/frames = list()
			var/frame_count = 1
			var/list/dirs_in_order = custom_accessory_dirs(document.dirs)
			for(var/pixel_dir in dirs_in_order)
				var/list/dir_frames = entry["data"]["[pixel_dir]"]
				if(!islist(dir_frames) || !length(dir_frames))
					return null
				frame_count = length(dir_frames)
			for(var/frame_index in 1 to frame_count)
				for(var/pixel_dir in dirs_in_order)
					var/list/frame = entry["data"]["[pixel_dir]"][frame_index]
					if(!islist(frame))
						return null
					frames += list(frame)

			var/state_name = document.build_state_name(gender, entry)
			// Delays must be one per frame; a stale/absent list would silently bake one frame.
			var/list/delays = islist(entry["delays"]) ? entry["delays"] : list(1)
			if(length(delays) != frame_count)
				delays = list()
				for(var/i in 1 to frame_count)
					delays += 1
			// Bake the state under its final name so Insert() can't pick up the wrong source
			// state from the intermediate icon.
			var/icon/state_icon = build_frame_icon(document.width, document.height, document.dirs, frames, state_name, delays, document.get_loop_count(), document.get_rewind())
			if(isnull(state_icon))
				return null

			for(var/pixel_dir in custom_accessory_dirs(document.dirs))
				out.Insert(state_icon, state_name, pixel_dir)

	for(var/state_name in document.get_expected_state_names())
		if(!icon_exists(out, state_name))
			stack_trace("custom_accessory_registry: bake for variant [document.key] produced no state '[state_name]'")
			return null

	return out

/// Build a single multi-direction /icon from one grid per direction, in DMI direction order.
/// `state_name` is the icon state the resulting file carries, which is also what Insert()
/// reads from when merging it into the accumulator.
/datum/custom_accessory_registry/proc/build_frame_icon(width, height, dirs, list/frames, state_name = "", list/delays = null, loop_count = 0, rewind = FALSE)
	if(!length(frames))
		return null

	// Mirrors /datum/sprite_editor_workspace/to_icon() exactly: a grid of frames laid out
	// in one PNG, with DMI metadata describing how many directions that grid holds.
	// `calculate_optimal_icon_grid_dimensions()` returns list(grid_height, grid_width) - in that
	// order, which is the opposite of what its name suggests. Both callers used to read it the other
	// way round; harmless while the grid is 1x1 or 2x2 (dirs is only ever 1 or 4, both symmetric),
	// but wrong the moment a state has a frame axis, where 3 frames x 4 dirs is a 3x4 grid and not
	// a 4x3 one.
	// `frames` is a flat, dir-major / frame-minor list: (dir1 f1, dir1 f2, ..., dir2 f1, ...). That is
	// the DMI convention - frames run across, directions down - so the grid is `frame_count` wide and
	// `dirs` tall, and the frame count comes from the flat list rather than from `dirs`.
	var/frame_count = max(1, round(length(frames) / max(1, dirs)))
	// One ROW per frame, one COLUMN per direction: cells are read row-major, so this makes the
	// order frame-major / dir-minor, which is what BYOND expects (see `bake()`).
	var/grid_width = dirs
	var/grid_height = frame_count
	var/file_width = width * grid_width
	var/file_height = height * grid_height

	var/pixels = reorder_pixels(width, height, grid_width, grid_height, frames)
	var/path = "tmp/custom_accessory_[++tmp_counter].png"

	var/result = rustg_dmi_create_png(path, "[file_width]", "[file_height]", pixels)
	if(result)
		stack_trace("custom_accessory_registry: create_png failed: [result]")
		return null

	var/list/state_data = list("name" = state_name, "dirs" = dirs)
	if(islist(delays) && length(delays))
		// The key is `delay`, singular, and length(delay) is what makes BYOND treat the state as
		// multi-frame. `code/__DEFINES/rust_g.dm` documents it as `delays`, which rust_g silently
		// ignores - producing a single-frame state with no error at all.
		state_data["delay"] = delays
		// rust_g rejects a zero `loop_count`, so "no loop hint" means omitting the key entirely.
		// Note its own reader reports neither key back, so these cannot be verified from DM - see the
		// README. `rewind` is the ping-pong flag.
		if(loop_count > 0)
			state_data["loop_count"] = loop_count
		if(rewind)
			state_data["rewind"] = TRUE
		// Looping is deliberately NOT set here. The metadata key is `loop_count`, it must be a
		// nonzero u32 (0 is rejected outright), and how a count maps onto BYOND's "loop forever" is
		// unverified - so a wag currently plays its frames once and stops. Worth settling before
		// animation is switched on: a tail wag is the obvious case that wants infinite looping.
	var/metadata = json_encode(list(
		"width" = width,
		"height" = height,
		"states" = list(state_data),
	))
	result = rustg_dmi_inject_metadata(path, metadata)
	if(result || !fexists(path))
		stack_trace("custom_accessory_registry: inject_metadata failed: [result]")
		fdel(path)
		return null

	var/icon/built = new(path)
	fdel(path)
	return built

/// A cached fully-transparent icon used as the Insert accumulator for a given shape.
/datum/custom_accessory_registry/proc/get_blank_base(width, height, dirs)
	var/cache_key = "[width]x[height]x[dirs]"
	var/icon/cached = blank_bases[cache_key]
	if(cached)
		return cached
	var/list/frames = list()
	for(var/direction in 1 to dirs)
		frames += list(custom_accessory_blank_frame(width, height))
	var/icon/base = build_frame_icon(width, height, dirs, frames)
	if(base)
		blank_bases[cache_key] = base
	return base

/// A grid of fully transparent pixels.
/proc/custom_accessory_blank_frame(width, height)
	var/list/frame = list()
	for(var/y in 1 to height)
		var/list/row = list()
		for(var/x in 1 to width)
			row += CUSTOM_ACCESSORY_TRANSPARENT
		frame += list(row)
	return frame

// ---------------------------------------------------------------------------
// Accessory instantiation
// ---------------------------------------------------------------------------

/**
 * Instantiate the document's variant as an instance of the *seed's own subtype*, then repoint
 * it at the baked art.
 *
 * Using the real subtype rather than a generic one means every behaviour the stock accessory
 * implements keeps working without delegation: is_hidden() (hats hiding ears), organ flags,
 * MOD overlay hooks, special dimensions, examine text. Only what the player authored - the
 * pixels and the colour slot set - is replaced.
 */
/datum/custom_accessory_registry/proc/make_accessory(datum/custom_accessory_document/document, icon/baked)
	var/seed_type = document.get_seed_type()
	if(isnull(seed_type) || !ispath(seed_type, /datum/sprite_accessory))
		return null

	var/datum/sprite_accessory/accessory = new seed_type()
	accessory.icon = baked
	accessory.icon_state = document.icon_state
	accessory.name = document.name
	accessory.key = document.carry["key"] || document.feature_key

	accessory.color_src = document.carry["color_src"]
	accessory.center = !!document.carry["center"]
	accessory.dimension_x = document.carry["dimension_x"] || document.width
	accessory.dimension_y = document.carry["dimension_y"] || document.height
	accessory.em_block = !!document.carry["em_block"]
	accessory.uses_emissives = !!document.carry["uses_emissives"]
	accessory.default_color = document.carry["default_color"]
	accessory.always_color_customizable = !!document.carry["always_color_customizable"]
	accessory.special_x_dimension = !!document.carry["special_x_dimension"]
	// Forced: a custom variant must never try to fetch a MODsuit overlay.
	accessory.use_custom_mod_icon = FALSE

	accessory.has_inner = document.has_inner
	accessory.gender_specific = document.gender_specific
	accessory.feature_key_override = document.feature_key_override
	// Recomputed from this variant's own art, never inherited from the stock probe.
	accessory.color_layer_names = document.get_declared_color_layer_names()

	// Never selectable by anyone else, and never considered for random generation.
	accessory.factual = TRUE
	accessory.natural_spawn = FALSE
	accessory.locked = TRUE
	accessory.ckey_whitelist = null

	accessory.custom_baked_icon = baked
	accessory.custom_source_hash = document.content_hash
	accessory.custom_source_key = document.key
	accessory.custom_state_suffixes = document.get_state_suffixes()
	// Vertical offset is hair-specific: only apply it to types that actually declare the var, and
	// only when the seed had one, so stock positioning is preserved exactly.
	if("y_offset" in accessory.vars)
		accessory.vars["y_offset"] = document.carry["y_offset"] || 0
	return accessory
