/**
 * Admin tooling for player-authored sprite variants.
 *
 * Wipe-only by design: an admin either leaves a variant alone or destroys it. There is no
 * hidden/disabled state to reason about in the resolver, the library or the UI.
 *
 * Everything here works off the on-disk index rather than the library cache, so an admin sees
 * what is actually stored - including variants whose owner is offline - and a wipe takes effect
 * for everyone by clearing the cache afterwards.
 */

ADMIN_VERB(custom_accessories_manager, R_ADMIN, "Custom Sprites Manager", "View and wipe player-authored sprite variants.", ADMIN_CATEGORY_MAIN)
	var/datum/custom_accessories_manager/manager = new()
	manager.ui_interact(user.mob)

/datum/custom_accessories_manager
	/// Cached row data, dropped whenever something is wiped.
	var/list/rows

/datum/custom_accessories_manager/ui_state(mob/user)
	return ADMIN_STATE(R_ADMIN)

/datum/custom_accessories_manager/ui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "CustomAccessoriesAdmin")
		ui.open()

/datum/custom_accessories_manager/ui_data(mob/user)
	. = list()
	.["owners"] = get_rows()
	.["limits"] = list(
		"maxCanvas" = custom_accessories_max_canvas(),
		"maxVariants" = custom_accessories_max_variants(),
	)

/datum/custom_accessories_manager/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state, mob/user)
	. = ..()
	if(.)
		return
	if(!check_rights(R_ADMIN))
		return

	.= TRUE
	switch(action)
		if("wipe")
			return wipe_variant(params["ckey"], params["key"], user)
		if("wipe_owner")
			return wipe_owner(params["ckey"], user)
		if("collect_garbage")
			return collect_garbage(params["ckey"], user)
		if("refresh")
			rows = null
			return TRUE
	return FALSE

/// Who performed an action. Tolerates a missing client so the paths stay testable.
/datum/custom_accessories_manager/proc/actor_name(mob/user)
	return istype(user) ? key_name(user) : "<no client>"

/// One audit line in both the admin log and the round's admin chat.
/datum/custom_accessories_manager/proc/audit(entry_text, mob/user)
	log_admin(entry_text)
	if(istype(user))
		message_admins(span_notice("[key_name_admin(user)] [copytext(entry_text, length("[key_name(user)] ") + 1)]"))

// ---------------------------------------------------------------------------
// Reading
// ---------------------------------------------------------------------------

/// Cache-busting reload of everything on disk.
/datum/custom_accessories_manager/proc/get_rows()
	if(isnull(rows))
		rows = build_rows()
	return rows

/// `list(list("ckey", "count", "variants" = list(...)))`, one entry per owner with a library.
/datum/custom_accessories_manager/proc/build_rows()
	. = list()
	var/list/owners = custom_accessory_admin_owner_dirs()
	for(var/owner_ckey in owners)
		var/list/variants = list()
		var/list/index = custom_accessory_admin_read_index(owners[owner_ckey])
		if(islist(index))
			for(var/key in index)
				var/list/entry = index[key]
				if(!islist(entry))
					continue
				variants += list(list(
					"key" = key,
					"name" = entry["name"] || "(unnamed)",
					"feature" = entry["feature_key"] || "?",
					"seededFrom" = entry["seeded_from"],
					"updatedAt" = entry["updated_at"],
					"contentHash" = entry["content_hash"],
				))
		if(!length(variants))
			continue
		// Most recently touched owners first: that is what an admin is usually chasing.
		var/owner_stamp = 0
		for(var/list/variant as anything in variants)
			owner_stamp = max(owner_stamp, variant["updatedAt"] || 0)
		. += list(list(
			"ckey" = owner_ckey,
			"count" = length(variants),
			"sortKey" = owner_stamp,
			"variants" = variants,
		))
	// Newest activity first: an admin is usually chasing something recent.
	. = sortTim(., GLOBAL_PROC_REF(cmp_custom_accessory_owner_row), FALSE)

/proc/cmp_custom_accessory_owner_row(list/a, list/b)
	return (a["sortKey"] || 0) - (b["sortKey"] || 0)

/// Every ckey with a custom-accessory directory: `ckey -> directory`.
/proc/custom_accessory_admin_owner_dirs()
	. = list()
	// flist() only lists a directory's contents when the path ends in "/", and marks
	// subdirectories with a trailing "/" of their own.
	var/list/letter_dirs = flist("data/player_saves/")
	if(!islist(letter_dirs))
		return .
	for(var/letter in letter_dirs)
		letter = strip_trailing_slash(letter)
		var/base = "data/player_saves/[letter]"
		var/list/owner_dirs = flist("[base]/")
		if(!islist(owner_dirs))
			continue
		for(var/owner_ckey in owner_dirs)
			owner_ckey = strip_trailing_slash(owner_ckey)
			var/directory = "[base]/[owner_ckey]/custom_accessories"
			if(!fexists("[directory]/index.json"))
				continue
			.[owner_ckey] = directory
	return .

/// Drop a single trailing slash, for names that came out of `flist()`.
/proc/strip_trailing_slash(name)
	if(istext(name) && length(name) > 1 && cmptext(copytext(name, -1), "/"))
		return copytext(name, 1, length(name))
	return name

/// The on-disk index of one owner, or null. Deliberately bypasses the library cache.
/proc/custom_accessory_admin_read_index(directory)
	if(!istext(directory) || !length(directory))
		return null
	var/path = "[directory]/index.json"
	if(!fexists(path))
		return null
	var/text = rustg_file_read(path)
	if(!istext(text) || !length(text))
		return null
	try
		var/decoded = json_decode(text)
		if(!islist(decoded) || !islist(decoded["variants"]))
			return null
		return decoded["variants"]
	catch(var/exception/error)
		log_world("custom_accessories: unreadable index at [path]: [error]")
		return null

/// Directory for one ckey, from the same layout the library uses.
/proc/custom_accessory_admin_directory(ckey)
	if(!istext(ckey) || !length(ckey))
		return null
	// Mirror of custom_accessory_library.New()'s path; no ckey sanitising needed because the
	// caller supplies keys that came out of that same directory listing.
	return "data/player_saves/[ckey[1]]/[ckey]/custom_accessories"

// ---------------------------------------------------------------------------
// Wiping
// ---------------------------------------------------------------------------

/datum/custom_accessories_manager/proc/wipe_variant(owner_ckey, key, mob/user)
	if(!istext(owner_ckey) || !istext(key))
		return FALSE
	var/directory = custom_accessory_admin_directory(owner_ckey)
	var/list/index = custom_accessory_admin_read_index(directory)
	var/list/entry = islist(index) ? index[key] : null
	if(!islist(entry))
		return FALSE

	// Go through the library API so the index and the file stay in step, on a freshly loaded
	// copy: a cached library may predate the admin's view.
	GLOB.custom_accessory_libraries -= owner_ckey
	var/datum/custom_accessory_library/library = get_custom_accessory_library(owner_ckey)
	if(isnull(library) || !library.remove(key))
		return FALSE
	GLOB.custom_accessory_libraries -= owner_ckey

	// The baked icon is keyed by content hash and shared between identical variants, so dropping
	// it here only costs a re-bake for anyone still pointing at the same art.
	var/content_hash = entry["content_hash"]
	if(istext(content_hash))
		GLOB.custom_accessory_registry.forget(content_hash)

	audit("[actor_name(user)] wiped the custom sprite '[entry["name"] || key]' ([entry["feature_key"]]) owned by [owner_ckey].", user)

	refresh_wiped_owners(owner_ckey, list(content_hash))

	rows = null
	return TRUE

/**
 * Make a wipe visible on characters that are already spawned.
 *
 * Two caches stand between the wipe and a live mob, and both have to be broken or the art stays
 * on screen:
 *
 * - the **limb icon cache** (`/mob/living/carbon/limb_icon_cache`) is static, has no eviction at
 *   all, and is keyed by `custom_<content_hash>`. Rebuilding a mob without pruning it first just
 *   re-serves the art that was wiped.
 * - each mob's own `icon_render_keys` then says "nothing changed" for that limb, so no rebuild
 *   would even be attempted.
 *
 * Only mobs whose DNA snapshots this owner are touched: that snapshot is what resolution keys off,
 * so a clone or a changeling wearing stolen DNA is included, and unrelated players are not
 * needlessly re-rendered.
 */
/datum/custom_accessories_manager/proc/refresh_wiped_owners(owner_ckey, list/hashes)
	if(!istext(owner_ckey))
		return 0
	if(!islist(hashes))
		hashes = list()

	// Prune once through any carbon: the cache is static, so one call covers every mob. Nothing to
	// prune when no carbon exists, because then nothing is cached either.
	for(var/mob/living/carbon/cached_owner in GLOB.mob_list)
		for(var/content_hash in hashes)
			if(istext(content_hash))
				cached_owner.custom_accessory_forget_cached_limbs("custom_[content_hash]")
		break

	var/refreshed = 0
	for(var/mob/living/carbon/human/wearer in GLOB.mob_list)
		if(!istype(wearer.dna) || wearer.dna.custom_accessory_owner != owner_ckey)
			continue
		// Force every limb to miss the cache, then let the normal passes re-resolve from DNA. A marker
		// that no longer resolves degrades to that feature's default, which is the documented
		// behaviour rather than a special case here.
		wearer.icon_render_keys = list()
		custom_accessory_refresh_appearance(wearer)
		refreshed++
	return refreshed

/datum/custom_accessories_manager/proc/wipe_owner(owner_ckey, mob/user)
	if(!istext(owner_ckey))
		return FALSE
	var/directory = custom_accessory_admin_directory(owner_ckey)
	var/list/index = custom_accessory_admin_read_index(directory)
	if(!islist(index) || !length(index))
		return FALSE

	var/wiped = 0
	var/list/hashes = list()
	// Read hashes before removal: the index is what carries them.
	for(var/key in index)
		var/list/entry = index[key]
		if(islist(entry) && istext(entry["content_hash"]))
			hashes += entry["content_hash"]

	GLOB.custom_accessory_libraries -= owner_ckey
	var/datum/custom_accessory_library/library = get_custom_accessory_library(owner_ckey)
	if(!isnull(library))
		for(var/key in index.Copy())
			if(library.remove(key))
				wiped++
	GLOB.custom_accessory_libraries -= owner_ckey

	for(var/content_hash in hashes)
		GLOB.custom_accessory_registry.forget(content_hash)

	audit("[actor_name(user)] wiped all [wiped] custom sprites owned by [owner_ckey].", user)

	refresh_wiped_owners(owner_ckey, hashes)

	rows = null
	return wiped > 0

/**
 * Delete variant files that no index refers to.
 *
 * These accumulate when a document write lands but the index update does not (a crash between
 * the two), and they are invisible to every other part of the system.
 */
/datum/custom_accessories_manager/proc/collect_garbage(owner_ckey, mob/user)
	if(!istext(owner_ckey))
		return FALSE
	var/directory = custom_accessory_admin_directory(owner_ckey)
	var/list/index = custom_accessory_admin_read_index(directory)
	if(!islist(index))
		return FALSE

	var/list/files = flist("[directory]/")
	if(!islist(files))
		return FALSE

	var/removed = 0
	for(var/file in files)
		if(file == "index.json" || !cmptext(copytext(file, -5), ".json"))
			continue
		var/key = copytext(file, 1, length(file) - 4)
		if(index[key])
			continue
		// Only ever delete names that look like our keys, so a stray file survives.
		if(!findtext(key, GLOB.custom_accessory_key_regex))
			continue
		if(fdel("[directory]/[file]"))
			removed++

	if(removed)
		audit("[actor_name(user)] removed [removed] orphaned custom sprite file(s) for [owner_ckey].", user)
		rows = null
	return removed > 0
