/**
 * Preference plumbing: letting a player-authored variant be *selected* like a stock one,
 * and the middleware that owns the create/rename/delete/edit lifecycle.
 *
 * The selection lives in the same place as before - a string in
 * `dna.mutant_bodyparts[feature][MUTANT_INDEX_NAME]` - but for a custom variant it is a
 * `"custom:<key>"` marker (see custom_accessory_resolution.dm).
 *
 * Stock choices are static and cached per preference type, shared by every player, so the
 * per-player variant list cannot live there. It comes from the middleware below instead.
 * The editor lifecycle itself lives in custom_accessory_editor.dm, which re-opens this type.
 */

// ---------------------------------------------------------------------------
// Preference acceptance
// ---------------------------------------------------------------------------

/// Remembers what a feature was set to before a custom variant replaced it, so deleting the
/// variant can restore the player's previous choice instead of dumping them back to "None".
/datum/preferences
	var/list/custom_accessory_previous = list()

// ---------------------------------------------------------------------------
// Which preferences can carry a custom variant
// ---------------------------------------------------------------------------
//
// Two unrelated preference hierarchies write a mutant-part name into
// `dna.mutant_bodyparts[feature][MUTANT_INDEX_NAME]` and render through
// `bodypart_overlay/mutant`: the mutant parts themselves (`mutant_choice`) and the genital family
// (`choiced/genital`, which is what breasts, butt, belly and friends use). Everything below is
// written against this pair of procs rather than against one concrete type, so a third hierarchy
// only needs the same two overrides.

/// Feature key this preference stores in `dna.mutant_bodyparts`, or null if it is not a part.
/datum/preference/choiced/proc/get_custom_feature_key()
	return null

/datum/preference/choiced/mutant_choice/get_custom_feature_key()
	return sprite_accessory_category || relevant_mutant_bodypart

/datum/preference/choiced/genital/get_custom_feature_key()
	return relevant_mutant_bodypart

/datum/preference/choiced/hairstyle/get_custom_feature_key()
	return "hair"

/datum/preference/choiced/facial_hairstyle/get_custom_feature_key()
	return "facial_hair"

/// The stock list this feature's variants are chosen from. Most live in
/// `SSaccessories.sprite_accessories`, but hair and facial hair have their own lists.
/datum/preference/choiced/proc/get_custom_stock_list()
	return SSaccessories.sprite_accessories[get_custom_feature_key()]

/datum/preference/choiced/hairstyle/get_custom_stock_list()
	return SSaccessories.hairstyles_list

/datum/preference/choiced/facial_hairstyle/get_custom_stock_list()
	return SSaccessories.facial_hairstyles_list

/// How a feature's art is addressed: mutant parts by layer/colour, hair by a single state name.
/proc/get_custom_accessory_state_naming(feature_key)
	switch(feature_key)
		if("hair", "facial_hair")
			return CUSTOM_ACCESSORY_NAMING_FLAT
	// A player-drawn bodypart is one image per gender, drawn by `get_limb_icon()` rather than by a
	// bodypart overlay, so it has its own state plan.
	if(custom_accessory_is_bodypart_feature(feature_key))
		return CUSTOM_ACCESSORY_NAMING_BODYPART
	return CUSTOM_ACCESSORY_NAMING_MUTANT

/// The stock accessory a blank variant borrows its layer/colour structure from.
/datum/preference/choiced/proc/get_custom_default_accessory_type()
	return null

/datum/preference/choiced/mutant_choice/get_custom_default_accessory_type()
	return default_accessory_type

/// Human-readable name for this feature in the Sprites page.
/datum/preference/choiced/proc/get_custom_feature_display_name()
	return capitalize(get_custom_feature_key())

/datum/preference/choiced/mutant_choice/get_custom_feature_display_name()
	return main_feature_name || ..()

/datum/preference/choiced/genital/get_custom_default_accessory_type()
	return default_accessory_type

/// Whether this preference can hold a custom variant at all.
/proc/custom_accessory_preference_is_customisable(datum/preference/preference)
	if(!istype(preference, /datum/preference/choiced))
		return FALSE
	var/datum/preference/choiced/choiced = preference
	var/feature_key = choiced.get_custom_feature_key()
	if(!istext(feature_key) || !length(feature_key))
		return FALSE
	if(!islist(choiced.get_custom_stock_list()))
		return FALSE
	// Features with fixed state suffixes bake art the player draws, so stock art that our naming
	// cannot reach is irrelevant for them (genitals: size/arousal keyed stock states).
	if(length(get_custom_accessory_state_suffixes(feature_key)))
		return TRUE
	// Hair-family art lives outside `sprite_accessories`, so the renderable probe does not apply;
	// its states are named after the accessory itself, which flat naming handles by construction.
	if(get_custom_accessory_state_naming(feature_key) == CUSTOM_ACCESSORY_NAMING_FLAT)
		return TRUE
	// Bodypart art is never stock sprite-accessory art: it is read straight off the bodypart type's
	// own icon by `seed_bodypart()`. The renderable probe would always answer no here, because these
	// features are deliberately absent from `SSaccessories.sprite_accessories`.
	if(custom_accessory_is_bodypart_feature(feature_key))
		return TRUE
	// Everything else is only offered when our naming can actually address its stock art;
	// offering an editor whose art can never be addressed produces an empty canvas.
	return custom_accessory_feature_is_renderable(feature_key)

/// Whether the owner of these preferences has authored `marker` for `feature_key`.
/proc/custom_accessory_is_owned(datum/preferences/preferences, feature_key, marker)
	if(!istext(feature_key) || !is_custom_accessory_name(marker))
		return FALSE
	var/ckey = preferences?.parent?.ckey
	if(!istext(ckey) || !length(ckey))
		return FALSE
	var/datum/custom_accessory_library/library = get_custom_accessory_library(ckey)
	if(isnull(library))
		return FALSE
	var/list/entry = library.get_entry(custom_accessory_key_from_name(marker))
	return !isnull(entry) && entry["feature_key"] == feature_key

/// A part preference's value is either a stock name or one of the player's own markers.
/// Anything else (a marker for another player, a wiped variant, garbage) falls back to the
/// stock default rather than being stored.
/proc/custom_accessory_deserialize_choice(datum/preference/choiced/preference, input, datum/preferences/preferences)
	if(is_custom_accessory_name(input) && custom_accessory_is_owned(preferences, preference.get_custom_feature_key(), input))
		return input
	return sanitize_inlist(input, preference.get_choices(), preference.create_default_value())

/datum/preference/choiced/mutant_choice/deserialize(input, datum/preferences/preferences)
	return custom_accessory_deserialize_choice(src, input, preferences)

/datum/preference/choiced/genital/deserialize(input, datum/preferences/preferences)
	return custom_accessory_deserialize_choice(src, input, preferences)

/datum/preference/choiced/hairstyle/deserialize(input, datum/preferences/preferences)
	return custom_accessory_deserialize_choice(src, input, preferences)

/datum/preference/choiced/facial_hairstyle/deserialize(input, datum/preferences/preferences)
	return custom_accessory_deserialize_choice(src, input, preferences)

/datum/preference/choiced/mutant_choice/is_valid(value, datum/preferences/preferences)
	if(is_custom_accessory_name(value))
		return custom_accessory_is_owned(preferences, get_custom_feature_key(), value)
	return ..()

/datum/preference/choiced/genital/is_valid(value, datum/preferences/preferences)
	if(is_custom_accessory_name(value))
		return custom_accessory_is_owned(preferences, get_custom_feature_key(), value)
	return ..()

/datum/preference/choiced/hairstyle/is_valid(value, datum/preferences/preferences)
	if(is_custom_accessory_name(value))
		return custom_accessory_is_owned(preferences, get_custom_feature_key(), value)
	return ..()

/datum/preference/choiced/facial_hairstyle/is_valid(value, datum/preferences/preferences)
	if(is_custom_accessory_name(value))
		return custom_accessory_is_owned(preferences, get_custom_feature_key(), value)
	return ..()

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// The preference type that carries a feature key, or null.
/proc/get_sprite_accessory_preference_type(feature_key)
	if(!istext(feature_key) || !length(feature_key))
		return null
	for(var/preference_type in GLOB.preference_entries)
		var/datum/preference/choiced/preference = GLOB.preference_entries[preference_type]
		if(!istype(preference))
			continue
		if(preference.get_custom_feature_key() == feature_key)
			return preference_type
	return null

/**
 * The size a feature is currently set to on this character, or null.
 *
 * Genital art is drawn from a state per size, so seeding a variant at the wrong size would open
 * the editor on art the player is not actually showing. Read from the character itself - the
 * preview body carries the applied preferences - and fall back to a small alias table for the
 * features whose DNA key does not match the organ slot (`testicles` draws from `balls_size`).
 */
/proc/get_custom_accessory_current_size(datum/preferences/preferences, feature_key)
	if(!istext(feature_key) || !length(feature_key))
		return null
	var/mob/living/carbon/human/who = preferences?.character_preview_view?.body
	if(!istype(who))
		var/mob/parent = preferences?.parent
		if(ishuman(parent))
			who = parent
	if(!istype(who) || isnull(who.dna))
		return null
	var/list/features = who.dna.features
	if(!islist(features))
		return null
	var/key = "[feature_key]_size"
	if(!isnum(features[key]) && feature_key == ORGAN_SLOT_TESTICLES)
		key = "balls_size"
	var/value = features[key]
	return isnum(value) ? value : null

/// Features whose states are keyed off runtime values (size, arousal, sheath) instead of the
/// accessory's `icon_state`, and the fixed suffixes a custom variant bakes for them.
///
/// Stock art is size-scaled and arousal-aware; a custom variant is one artwork the player drew,
/// offered in its unaroused and aroused forms where the organ has one.
/proc/get_custom_accessory_state_suffixes(feature_key)
	switch(feature_key)
		// Penis adds a sheathed form: stock art hides the penis inside a sheath or slit by drawing
		// a different state, and the state name carries the sheath token we no longer use. A third
		// authored state keeps that behaviour - left blank, a sheathed custom penis draws nothing.
		if(ORGAN_SLOT_PENIS)
			return list("custom", "custom_aroused", "custom_sheathed")
		if(ORGAN_SLOT_VAGINA)
			return list("custom", "custom_aroused")
		if(ORGAN_SLOT_BREASTS, ORGAN_SLOT_TESTICLES, ORGAN_SLOT_BUTT, ORGAN_SLOT_BELLY)
			return list("custom")
	return null

/// The `tri_color` preference type that carries this feature's three tint colours, or null.
/proc/get_mutant_color_preference_type(feature_key)
	if(!istext(feature_key) || !length(feature_key))
		return null
	for(var/preference_type in GLOB.preference_entries)
		var/datum/preference/tri_color/preference = GLOB.preference_entries[preference_type]
		if(!istype(preference))
			continue
		if(preference.relevant_mutant_bodypart == feature_key)
			return preference_type
	return null

/// Anything that looks like an HTML tag, removed wholesale. strip_html() only removes the
/// angle brackets and leaves the tag name behind, which is not what we want for a name.
GLOBAL_DATUM_INIT(custom_accessory_html_tags, /regex, regex("<\[^>]*>", "g"))
/// Characters that have no business in a name and could break out of markup or quoting.
GLOBAL_DATUM_INIT(custom_accessory_name_bad_chars, /regex, regex("\[<>&\"']", "g"))

/// The savefile key of the tri-colour preference that carries this feature's tints.
/proc/get_mutant_colour_preference_key(feature_key)
	var/colour_type = get_mutant_color_preference_type(feature_key)
	if(isnull(colour_type))
		return null
	var/datum/preference/preference = GLOB.preference_entries[colour_type]
	return preference?.savefile_key

/// Clamp/sanitise a player-chosen variant name. Names are owner-visible only, but they reach
/// TGUI and admin tooling, so no markup and no quote characters.
/proc/sanitize_custom_accessory_name(requested, fallback)
	var/clean = istext(requested) ? requested : ""
	clean = replacetext(clean, GLOB.custom_accessory_html_tags, "")
	clean = replacetext(clean, GLOB.custom_accessory_name_bad_chars, "")
	clean = trim(clean)
	clean = copytext(clean, 1, CUSTOM_ACCESSORY_MAX_NAME_LENGTH + 1)
	clean = trim(clean)
	if(!length(clean))
		return fallback
	return clean

/// Whether a stock accessory may be used as a seed. Mirrors the gating the stock dropdown
/// applies, so a custom variant can't be used to obtain gated art.
/proc/custom_accessory_seed_is_allowed(datum/sprite_accessory/seed, ckey)
	if(!istype(seed) || !seed.factual)
		return FALSE
	if(length(seed.ckey_whitelist) && !seed.ckey_whitelist[ckey])
		return FALSE
	if(seed.erp_accessory && CONFIG_GET(flag/disable_erp_preferences))
		return FALSE
	return TRUE

// ---------------------------------------------------------------------------
// Middleware
// ---------------------------------------------------------------------------

/datum/preference_middleware/custom_accessories
	action_delegations = list(
		"createCustomAccessory" = PROC_REF(create_variant),
		// Markings are not a preference: they live in `preferences.body_markings`, so creating one has
		// its own entry point rather than going through `create_variant()`'s select-a-preference step.
		"createCustomMarking" = PROC_REF(create_marking_variant),
		"renameCustomAccessory" = PROC_REF(rename_variant),
		"deleteCustomAccessory" = PROC_REF(delete_variant),
		"editCustomAccessory" = PROC_REF(open_editor),
		"spriteEditorCommand" = PROC_REF(editor_command),
		"applyCustomAccessoryEditor" = PROC_REF(apply_editor),
		"setCustomAccessoryColorSpace" = PROC_REF(set_color_space),
		"closeCustomAccessoryEditor" = PROC_REF(close_editor),
		"dismissCustomAccessoryMessage" = PROC_REF(dismiss_feedback),
		"refreshCustomAccessoryPreview" = PROC_REF(refresh_preview),
		"setCustomAccessoryPreviewDir" = PROC_REF(set_preview_dir),
		"mirrorCustomAccessoryDirs" = PROC_REF(mirror_dirs),
		"setCustomAccessoryColorSlots" = PROC_REF(set_colour_slots),
		"resizeCustomAccessoryCanvas" = PROC_REF(resize_canvas),
		// Animation: the editor authors one frame at a time (see custom_accessory_editor.dm).
		"setCustomAccessoryFrame" = PROC_REF(set_editing_frame),
		"addCustomAccessoryFrame" = PROC_REF(add_frame),
		"removeCustomAccessoryFrame" = PROC_REF(remove_frame),
		"setCustomAccessoryFrameDelay" = PROC_REF(set_frame_delay),
		"clearCustomAccessoryFrame" = PROC_REF(clear_frame),
		"setCustomAccessoryLoop" = PROC_REF(set_loop),
		"setCustomAccessoryRewind" = PROC_REF(set_rewind),
	)

	/// The variant currently open in the editor, or null when closed.
	var/datum/custom_accessory_document/editing_document
	/// The paint surface mirroring that variant's layers.
	var/datum/sprite_editor_workspace/editing_workspace
	/// Which frame the editor is currently authoring (1-based). The workspace holds exactly one
	/// frame at a time; switching frames syncs the current one back first.
	var/editing_frame = 1
	/// Feature key of the variant being edited.
	var/editing_feature_key
	/// Variant key of the variant being edited.
	var/editing_key
	/// A one-shot message for the UI to surface, or null.
	var/feedback
	/// Workspace layer index -> index into `editing_document.outputs`.
	var/list/editing_layer_map
	/// Pending debounced preview rebuild, or null.
	var/preview_refresh_timer
	/// Render-key prefix of the last unsaved preview state, so it can be pruned from the
	/// shared limb icon cache (which has no eviction of its own).
	var/preview_cache_needle

/datum/preference_middleware/custom_accessories/Destroy()
	discard_editor()
	return ..()

/datum/preference_middleware/custom_accessories/get_ui_data(mob/user)
	return list(
		"custom_accessory_features" = build_feature_entries(),
		"custom_accessory_limits" = list(
			"maxCanvas" = custom_accessories_max_canvas(),
			"maxVariants" = custom_accessories_max_variants(),
		),
		"custom_accessory_editor" = build_editor_data(),
		"custom_accessory_message" = feedback,
	)

/// Surface a failure to the player rather than silently doing nothing.
/datum/preference_middleware/custom_accessories/proc/set_feedback(message)
	feedback = message
	return TRUE

/// Every customisable feature, with the current selection and the player's own variants.
/// This is what the "Sprites" preferences page lists; it never loads pixel data.
/datum/preference_middleware/custom_accessories/proc/build_feature_entries()
	. = list()
	var/datum/custom_accessory_library/library = get_player_library()
	var/ckey = preferences?.parent?.ckey

	for(var/preference_type in GLOB.preference_entries)
		var/datum/preference/choiced/preference = GLOB.preference_entries[preference_type]
		// Mutant parts and the genital family both qualify; the gate is the shared pair of procs.
		if(!custom_accessory_preference_is_customisable(preference))
			continue
		var/feature_key = preference.get_custom_feature_key()

		var/list/variants = list()
		if(!isnull(library))
			for(var/key in library.index)
				var/list/entry = library.index[key]
				if(entry["feature_key"] != feature_key)
					continue
				variants += list(list(
					"key" = key,
					"name" = entry["name"],
					// Lets the UI offer "create from the same source" when a custom
					// variant is already selected.
					"seed" = entry["seeded_from"],
					"updatedAt" = entry["updated_at"],
				))

		// What "Create" would seed from. A blank/"None" selection is not a usable source,
		// so the UI disables Create rather than letting the server reject it silently.
		var/current = preferences.read_preference(preference_type)
		var/seed_name = null
		if(!is_custom_accessory_name(current))
			// Ask the preference for its own option table rather than a specific `sprite_accessories`
			// lookup: bodypart appearance options live in their own module, not in that list, so a
			// hardcoded lookup silently offered a blank canvas instead of "start from what I have".
			var/datum/preference/choiced/seed_preference = preference
			var/list/seed_options = seed_preference.get_custom_stock_list()
			var/datum/sprite_accessory/current_seed = islist(seed_options) ? seed_options[current] : null
			if(custom_accessory_seed_is_allowed(current_seed, ckey))
				seed_name = current

		. += list(list(
			"key" = feature_key,
			"name" = preference.get_custom_feature_display_name(),
			"current" = current,
			"seed" = seed_name,
			"preferenceKey" = preference.savefile_key,
			"colourPreferenceKey" = get_mutant_colour_preference_key(feature_key),
			"variants" = variants,
		))

	return .

/// Selecting any mutant part re-resolves the preview's overlays, so a custom sprite shows up
/// the moment it is picked rather than on the next full appearance rebuild.
/datum/preference_middleware/custom_accessories/post_set_preference(mob/user, preference, value)
	var/datum/preference/choiced/part_preference = GLOB.preference_entries_by_key[preference]
	if(!custom_accessory_preference_is_customisable(part_preference))
		return FALSE
	custom_accessory_refresh_appearance(preferences.character_preview_view?.body)
	return FALSE

/// The library for the player currently using the preferences menu, or null.
/datum/preference_middleware/custom_accessories/proc/get_player_library()
	if(!custom_accessories_enabled())
		return null
	var/ckey = preferences?.parent?.ckey
	if(!istext(ckey) || !length(ckey))
		return null
	return get_custom_accessory_library(ckey)

// ---------------------------------------------------------------------------
// Create / rename / delete
// ---------------------------------------------------------------------------

/// Create a variant for `feature`, seeded from the stock accessory named `seed`, select it,
/// and open it in the editor so the player can start working immediately.
/datum/preference_middleware/custom_accessories/proc/create_variant(list/params, mob/user)
	var/datum/custom_accessory_library/library = get_player_library()
	if(isnull(library))
		return set_feedback("Sprite editing is unavailable.")
	if(library.count() >= custom_accessories_max_variants())
		return set_feedback("You have reached the limit of [custom_accessories_max_variants()] custom sprites.")

	var/feature_key = params["feature"]
	var/seed_name = params["seed"]
	var/preference_type = get_sprite_accessory_preference_type(feature_key)
	if(isnull(preference_type))
		return set_feedback("That part cannot be customised.")

	// Hair-family features draw from their own lists, so the stock source comes from the
	// preference rather than a hardcoded lookup (which made "Create" a silent no-op for hair).
	var/datum/preference/choiced/stock_preference = GLOB.preference_entries[preference_type]
	var/list/feature_list = stock_preference?.get_custom_stock_list()
	if(!islist(feature_list))
		return set_feedback("That part has no sprite list.")

	// A usable seed is optional: with none, this is "start from scratch".
	var/datum/sprite_accessory/seed
	if(istext(seed_name))
		var/datum/sprite_accessory/candidate = feature_list[seed_name]
		// A custom variant must never become a way around a whitelisted or ERP-gated part.
		if(istype(candidate) && custom_accessory_seed_is_allowed(candidate, library.ckey))
			seed = candidate
	var/wants_blank = isnull(seed)
	if(wants_blank)
		// Borrow the structure (render layers, colour mode) from the feature's own default
		// accessory, which is what a blank variant should look like structurally.
		var/datum/preference/choiced/part_preference = GLOB.preference_entries[preference_type]
		var/default_type = part_preference?.get_custom_default_accessory_type()
		if(ispath(default_type))
			seed = new default_type()

	var/datum/custom_accessory_document/document = new()
	document.ckey = library.ckey
	document.feature_key = feature_key
	document.seeded_from = wants_blank ? null : seed_name
	document.name = sanitize_custom_accessory_name(params["name"], wants_blank ? "[capitalize(feature_key)] (custom)" : seed_name)

	// A blank variant starts at one tile, which is the frame the game draws in. A seeded one takes
	// the imported art's own dimensions.
	var/blank_edge = CUSTOM_ACCESSORY_MIN_CANVAS
	document.width = blank_edge
	document.height = blank_edge
	document.dirs = 4
	// Genital features key their states off runtime size/arousal, so a custom variant bakes fixed
	// suffixes instead: `custom`, plus `custom_aroused` where the organ has an arousal form.
	// Hair-family art is one state per icon, so it bakes with flat naming and a single colour.
	document.state_naming = get_custom_accessory_state_naming(feature_key)
	if(document.state_naming == CUSTOM_ACCESSORY_NAMING_FLAT)
		document.carry["color_src"] = USE_ONE_COLOR
		// Flat art is addressed by its own state name, so it must never be "none": the hair render
		// path treats that as "no hair" and draws nothing. Blank variants inherit the default
		// style's `icon_state`, which is exactly "none".
		if(!istext(document.icon_state) || !length(document.icon_state) || document.icon_state == SPRITE_ACCESSORY_NONE)
			document.icon_state = "custom"
		document.state_suffixes = list(document.icon_state)
	var/list/fixed_states = get_custom_accessory_state_suffixes(feature_key)
	if(length(fixed_states))
		document.state_suffixes = fixed_states
		// The renderer picks the `m_`/`f_` prefix from the limb's gender, while stock genital art
		// only ships `m_`. Baking both costs nothing and guarantees whichever is asked for exists.
		document.gender_specific = TRUE

	// Seeding is best-effort: art that doesn't fit the canvas leaves a blank variant rather
	// than silently cropping the player's sprite.
	var/is_bodypart = (document.state_naming == CUSTOM_ACCESSORY_NAMING_BODYPART)
	var/imported = FALSE
	if(is_bodypart)
		// A bodypart's source art is the limb the player is currently showing, read off the bodypart
		// type itself rather than from a sprite accessory. `seed_bodypart()` always leaves a valid,
		// openable document (a one-tile blank canvas at worst), so there is no fallback path here.
		var/datum/sprite_accessory/bodypart/bodypart_seed = seed
		var/obj/item/bodypart/donor = istype(bodypart_seed) ? bodypart_seed.donor_bodypart_type : null
		// `preferences` is passed only when the player picked an actual source. `seed_bodypart()` uses
		// it to resolve the "Normal" entry (and any other donor-less one) to the wearer's own limb, so
		// handing it a deliberate blank request would make "start from scratch" impossible.
		var/datum/preferences/seed_preferences = wants_blank ? null : preferences
		imported = document.seed_bodypart(donor, custom_accessory_bodypart_zone_from_feature(feature_key), seed_preferences)
	else
		// `seed_from_stock` always carries metadata first, so even a failed import leaves a renderable,
		// openable document.
		var/current_size = get_custom_accessory_current_size(preferences, feature_key)
		imported = !isnull(seed) && document.seed_from_stock(seed, current_size) && islist(document.outputs) && length(document.outputs)
	if(!imported)
		document.width = blank_edge
		document.height = blank_edge
		document.dirs = 4
		document.create_blank_outputs()
		// A feature with fixed state suffixes has no importable stock art by design (genital art is
		// size/arousal keyed), so failing to import here is expected rather than a surprise.
		if(!wants_blank && !length(fixed_states))
			set_feedback("That part's art is too big to import, so you are starting from a blank canvas.")

	// Set after seeding: `carry_metadata_from()` copies the seed's `icon_state`, which would
	// otherwise put the stock name on a variant whose states are named `custom`.
	if(length(fixed_states))
		document.icon_state = fixed_states[1]

	if(is_bodypart)
		// A bodypart is tinted as a whole by the limb's own `draw_color` and bakes one unsuffixed state
		// per gender, so it takes no colour slots at all: `ensure_colour_slots()` would declare slots
		// that no state addresses, and matrixed colours would ask for `_primary` states that are never
		// baked. `seed_bodypart()` has already set `color_src` to USE_ONE_COLOR.
		document.color_layer_names = list()
	else
		// A blank variant borrows the feature's placeholder accessory for structure, and that
		// placeholder may be untinted even when nothing real is.
		document.clamp_color_space_to_feature()
		if(wants_blank)
			// Blank variants are tinted by default: that is what nearly every mutant feature uses, and
			// it means a freshly created part follows the character's colours instead of ignoring them.
			if(custom_accessory_feature_color_spaces(feature_key)["tinted"])
				document.carry["color_src"] = USE_MATRIXED_COLORS
		// A placeholder usually carries no colour states, which would leave a matrixed blank variant
		// declaring no slots at all - and a part with no slots draws nothing.
		document.ensure_colour_slots()
	qdel(seed)

	document.generate_key()
	document.created_at = world.realtime
	document.updated_at = document.created_at

	if(!library.store_document(document))
		qdel(document)
		return set_feedback("Could not save the new sprite.")

	// Remember what was selected before, so deleting this variant can put it back.
	var/datum/preference/choiced/part_preference = GLOB.preference_entries[preference_type]
	var/previous = preferences.read_preference(preference_type)
	preferences.custom_accessory_previous["[preferences.default_slot]|[feature_key]"] = previous

	if(!preferences.update_preference(part_preference, make_custom_accessory_name(document.key)))
		// The sprite exists either way; the player may just not have the part enabled.
		set_feedback("Created \"[document.name]\", but it could not be selected. Enable the part first?")
	open_document(document)
	return TRUE

/**
 * Create a player-drawn body marking and put it on this limb.
 *
 * Deliberately separate from `create_variant()`: a marking is not a `choiced` preference, so there is
 * no savefile key to select. Selection means splicing the `custom:<key>` marker into
 * `preferences.body_markings[limb_slot]`, which is an assoc list of `name -> list(colour, emissive)`
 * and may hold several markings at once. The seed's colour and emissive are carried over, so the new
 * marking appears in the colour the stock one had rather than resetting to white.
 *
 * `params`: feature ("body_marking_<zone>"), limb_slot (BODY_ZONE_*), seed (stock marking name), name,
 * and optionally `replace` (the marker/name to swap out; defaults to the seed).
 */
/datum/preference_middleware/custom_accessories/proc/create_marking_variant(list/params, mob/user)
	var/datum/custom_accessory_library/library = get_player_library()
	if(isnull(library))
		return set_feedback("Sprite editing is unavailable.")
	if(library.count() >= custom_accessories_max_variants())
		return set_feedback("You have reached the limit of [custom_accessories_max_variants()] custom sprites.")

	var/feature_key = params["feature"]
	var/limb_slot = params["limb_slot"]
	if(!custom_accessory_is_marking_feature(feature_key) || !istext(limb_slot) || !length(limb_slot))
		return set_feedback("That marking cannot be customised.")

	var/seed_name = params["seed"]
	var/datum/body_marking/seed = istext(seed_name) ? GLOB.body_markings[seed_name] : null

	var/list/marking_slots = preferences.body_markings[limb_slot]
	var/list/seed_colours = islist(marking_slots) ? marking_slots[seed_name] : null
	var/seed_colour = (islist(seed_colours) && istext(seed_colours[1])) ? seed_colours[1] : "#FFFFFF"
	var/seed_emissive = (islist(seed_colours) && seed_colours[2]) ? TRUE : FALSE

	var/datum/custom_accessory_document/document = new()
	document.ckey = library.ckey
	document.feature_key = feature_key
	document.seeded_from = seed_name
	document.name = sanitize_custom_accessory_name(params["name"], "[capitalize(limb_slot)] marking (custom)")
	document.state_naming = CUSTOM_ACCESSORY_NAMING_MARKING
	document.seed_marking(seed, limb_slot)
	document.generate_key()
	document.created_at = world.realtime
	document.updated_at = document.created_at

	if(!library.store_document(document))
		qdel(document)
		return set_feedback("Could not save the new marking.")

	var/marker = make_custom_accessory_name(document.key)
	// Swap the entry the player was editing for the new marker, keeping its colour and emissive. If
	// it was not in the list (e.g. seeding from a marking they had already removed) just append.
	if(!islist(preferences.body_markings[limb_slot]))
		preferences.body_markings[limb_slot] = list()
	preferences.body_markings[limb_slot] -= istext(seed_name) ? seed_name : params["replace"]
	preferences.body_markings[limb_slot][marker] = list(seed_colour, seed_emissive)

	custom_accessory_refresh_appearance(preferences.character_preview_view?.body)
	open_document(document)
	return TRUE
/// Rename a variant. Metadata only, so the baked icon (and its cache entry) is untouched.
/datum/preference_middleware/custom_accessories/proc/rename_variant(list/params, mob/user)
	var/datum/custom_accessory_library/library = get_player_library()
	if(isnull(library))
		return FALSE
	var/key = params["key"]
	if(!library.owns(key))
		return FALSE

	var/datum/custom_accessory_document/document = library.fetch_document(key)
	if(isnull(document))
		return set_feedback("Could not read that sprite's data.")
	document.name = sanitize_custom_accessory_name(params["name"], document.name)
	var/stored = library.store_document(document)
	qdel(document)
	if(!stored)
		return set_feedback("Could not save the new name.")
	feedback = null
	return TRUE

/// Delete a variant. Any character still pointing at it reverts to that feature's stock
/// default - the UI is responsible for warning about that before calling this.
/datum/preference_middleware/custom_accessories/proc/delete_variant(list/params, mob/user)
	var/datum/custom_accessory_library/library = get_player_library()
	if(isnull(library))
		return FALSE
	var/key = params["key"]
	var/list/entry = library.get_entry(key)
	if(isnull(entry))
		return FALSE

	if(editing_key == key)
		discard_editor()

	var/content_hash = entry["content_hash"]
	var/feature_key = entry["feature_key"]
	if(!library.remove(key))
		return FALSE
	if(istext(content_hash))
		GLOB.custom_accessory_registry.forget(content_hash)

	custom_accessory_revert_selection(make_custom_accessory_name(key), feature_key)
	feedback = null
	return TRUE

/datum/preference_middleware/custom_accessories/proc/dismiss_feedback(list/params, mob/user)
	feedback = null
	return TRUE

/// Reset every mutant-bodypart preference on this slot that currently points at `marker`.
/**
 * Put back whatever this slot was showing before the deleted `marker` replaced it.
 *
 * Deleting a variant used to dump the player back to "None", which lost their old part if they
 * had only created the variant to try something out. The remembered previous value is used
 * when it is still a legal selection, and the stock default only as a last resort.
 */
/datum/preference_middleware/custom_accessories/proc/custom_accessory_revert_selection(marker, feature_key)
	for(var/preference_type in GLOB.preference_entries)
		var/datum/preference/choiced/preference = GLOB.preference_entries[preference_type]
		if(!custom_accessory_preference_is_customisable(preference))
			continue
		if(preferences.read_preference(preference_type) != marker)
			continue

		var/previous_key = "[preferences.default_slot]|[feature_key]"
		var/previous = preferences.custom_accessory_previous[previous_key]
		preferences.custom_accessory_previous -= previous_key

		var/replacement = preference.create_default_value()
		if(istext(previous) && previous != marker)
			if(is_custom_accessory_name(previous))
				if(custom_accessory_is_owned(preferences, feature_key, previous))
					replacement = previous
			else if(previous in preference.get_choices())
				replacement = previous

		preferences.update_preference(preference, replacement)
	return TRUE
