/**
 * Resolving a stored custom-variant marker back into a renderable accessory.
 *
 * A custom variant is selected the same way as a stock one: a string in
 * `dna.mutant_bodyparts[feature][MUTANT_INDEX_NAME]`. For customs that string is
 * `"custom:<key>"`, which can never exist in the stock `SSaccessories` lists - so every
 * lookup path has to resolve it before the stock lookup, and degrade to that feature's
 * blank accessory rather than CRASH if it can't.
 *
 * Ownership comes from the DNA, not from the mob currently wearing it, so a clone of the
 * character looks right and a changeling wearing stolen DNA shows the owner's art.
 */

/// Prefix marking a mutant-bodypart name as a player-authored variant.
#define CUSTOM_ACCESSORY_NAME_PREFIX "custom:"

/**
 * Drop cached limb icons whose render key mentions `needle`.
 *
 * `limb_icon_cache` is a static list with no eviction at all, and every distinct edit state of a
 * custom variant has its own render key, so painting would otherwise add an entry per limb per
 * state forever. Our keys carry a `custom_<content_hash>` marker, so they can be pruned
 * precisely without touching anyone else's entries.
 */
/mob/living/carbon/proc/custom_accessory_forget_cached_limbs(needle)
	if(!istext(needle) || !length(needle))
		return 0
	var/removed = 0
	for(var/key in limb_icon_cache)
		if(findtext(key, needle))
			limb_icon_cache -= key
			removed++
	return removed

/// DNA-side owner of any custom variants in this DNA. Set when preferences are applied.
/datum/dna
	var/custom_accessory_owner

/datum/sprite_accessory
	/// The variant key this was built from. Null on stock accessories.
	var/custom_source_key

/// Whether a stored accessory name is a custom-variant marker rather than a stock name.
/proc/is_custom_accessory_name(value)
	return istext(value) && findtext(value, CUSTOM_ACCESSORY_NAME_PREFIX) == 1

/// The marker to store in place of a stock accessory name.
/proc/make_custom_accessory_name(key)
	return "[CUSTOM_ACCESSORY_NAME_PREFIX][key]"

// ---------------------------------------------------------------------------
// Player-drawn bodyparts
// ---------------------------------------------------------------------------
//
// A bodypart variant is not a `bodypart_overlay/mutant`: it replaces the single base image
// `get_limb_icon()` builds, so it is resolved from the same DNA key Bodypart Appearance stores its
// selection in (`bodypart_appearance_<zone>`) rather than from a mutant-part name. Everything else -
// the library, the bake, the owner snapshot, the degrade-to-nothing failure mode - is shared.

/**
 * The player-drawn bodypart this limb should render with, or null to draw the species' own art.
 *
 * Called from `get_limb_icon()` and `generate_icon_key()`, i.e. only on a limb-icon cache miss, so
 * the library/document fetch behind `resolve_custom_accessory_for_dna()` happens about as often as
 * the mutant-overlay equivalent does.
 */
/proc/custom_bodypart_appearance_datum(mob/living/carbon/human/owner, body_zone)
	if(!ishuman(owner) || isnull(owner.dna) || !istext(body_zone))
		return null
	var/list/features = owner.dna.features
	if(!islist(features))
		return null
	var/marker = features["bodypart_appearance_[body_zone]"]
	if(!is_custom_accessory_name(marker))
		return null
	var/feature_key = bodypart_appearance_feature_key(body_zone)
	if(!istext(feature_key))
		return null
	return resolve_custom_accessory_for_dna(owner.dna, feature_key, marker)

/**
 * The icon state a player-drawn bodypart bakes under.
 *
 * One image per gender, and both genders bake from the same artwork, so a limb that is not
 * dimorphic asks for `_m` - which is exactly what `build_state_name()` names it.
 */
/proc/custom_bodypart_appearance_state(body_zone, is_dimorphic, limb_gender)
	return "[body_zone]_[is_dimorphic ? limb_gender : "m"]"

// ---------------------------------------------------------------------------
// Player-drawn body markings
// ---------------------------------------------------------------------------
//
// A marking is drawn as its own overlay on top of the limb, so unlike a bodypart it does not replace
// anything: `get_limb_icon()` resolves the marker where it would have looked the marking up in
// `GLOB.body_markings`. Its colour and emissive are NOT part of the document - the overlay takes
// both from `preferences.body_markings[zone][key]`, which is what lets one artwork be tinted per
// character and glow without baking either in.

/**
 * The player-drawn marking behind a `custom:<key>` marker on this limb, or null.
 *
 * `body_zone` is the zone the marking belongs to (for a hand marking that is the arm's `aux_zone`,
 * which is what the hand marking loop iterates), and it also names the baked state.
 */
/proc/custom_marking_appearance_datum(mob/living/carbon/human/owner, body_zone, marking_key)
	if(!ishuman(owner) || isnull(owner.dna) || !istext(body_zone))
		return null
	if(!custom_accessory_is_marking_feature("[CUSTOM_ACCESSORY_MARKING_PREFIX][body_zone]"))
		return null
	return resolve_custom_accessory_for_dna(owner.dna, "[CUSTOM_ACCESSORY_MARKING_PREFIX][body_zone]", marking_key)

/// The feature key a marking zone uses ("head" -> "body_marking_head").
/proc/custom_accessory_marking_feature_key(body_zone)
	return "[CUSTOM_ACCESSORY_MARKING_PREFIX][body_zone]"

/// Pull the variant key back out of a marker. Returns null for non-markers.
/proc/custom_accessory_key_from_name(value)
	if(!is_custom_accessory_name(value))
		return null
	return copytext(value, length(CUSTOM_ACCESSORY_NAME_PREFIX) + 1)

/**
 * Resolve a custom marker for a piece of DNA.
 *
 * Prefers the snapshot stored on the DNA so clones and stolen DNA render correctly; falls
 * back to the live holder's ckey for mobs that predate the snapshot. Returns null when the
 * variant is gone (wiped, corrupt, wrong owner), which every caller turns into that
 * feature's blank accessory.
 */
/proc/resolve_custom_accessory_for_dna(datum/dna/dna, feature_key, marker)
	if(!is_custom_accessory_name(marker))
		return null
	var/key = custom_accessory_key_from_name(marker)
	if(!istext(key) || !length(key))
		return null
	var/owner = dna?.custom_accessory_owner
	if(!istext(owner) || !length(owner))
		owner = dna?.holder?.ckey
	return resolve_custom_accessory(owner, feature_key, key)

// ---------------------------------------------------------------------------
// Overlay integration
// ---------------------------------------------------------------------------

/// The accessory a feature falls back to when a custom variant can't be resolved.
/// Prefers the feature's own "None" so a broken variant renders as nothing rather than as
/// arbitrary stock art the player never chose.
/datum/bodypart_overlay/mutant/proc/fetch_default_sprite_datum()
	var/list/feature_list = get_global_feature_list()
	if(!length(feature_list))
		return null
	var/datum/sprite_accessory/blank = feature_list[SPRITE_ACCESSORY_NONE]
	if(!isnull(blank))
		return blank
	// No "None" in this feature: any accessory is better than a null sprite_datum, which
	// get_images() would CRASH on.
	for(var/name in feature_list)
		return feature_list[name]
	return null

/**
 * Override of the Bubber proc (modular_zubbers/code/datums/bodypart_overlays/
 * mutant_bodypart_overlay.dm) that resolves custom markers before the stock lookup.
 * Kept in sync with the original; if that proc changes, this must follow.
 */
/datum/bodypart_overlay/mutant/set_appearance_from_dna(datum/dna/dna, accessory_name, feature_key, obj/item/bodypart/limb)
	if(isnull(feature_key))
		feature_key = src.feature_key
	var/list/mutantparts_list = dna.mutant_bodyparts
	if(isnull(mutantparts_list[feature_key]))
		return FALSE
	var/list/mutant_part = mutantparts_list[feature_key]

	var/requested = accessory_name ? accessory_name : mutant_part[MUTANT_INDEX_NAME]
	var/datum/sprite_accessory/resolved
	if(is_custom_accessory_name(requested))
		resolved = resolve_custom_accessory_for_dna(dna, feature_key, requested)
	else
		resolved = fetch_sprite_datum_from_name(requested)
	if(isnull(resolved))
		resolved = fetch_default_sprite_datum()
	if(isnull(resolved))
		CRASH("External organ [type] could not resolve any sprite accessory for feature '[feature_key]'")
	sprite_datum = resolved

	modsuit_affected = sprite_datum.use_custom_mod_icon
	draw_color = mutantparts_list[feature_key][MUTANT_INDEX_COLOR_LIST]
	build_emissive_eligibility(mutantparts_list[feature_key][MUTANT_INDEX_EMISSIVE_LIST])
	return TRUE

/**
 * Override of the Bubber proc. Keeps three cases from falling into the stock-only lookup:
 *
 * - a custom variant re-applied by its own name (wings extending/retracting restyle through
 *   `sprite_datum.name`, and the open-wings list has no such entry);
 * - a `custom:` marker arriving without DNA context (`mutate_feature()` from a DNA block);
 * - any other miss while we are already showing a custom variant, where keeping the art is
 *   strictly better than rendering nothing.
 *
 * Stock accessories keep the original crash-on-missing behaviour, which is load-bearing for
 * catching genuine bugs.
 */
/datum/bodypart_overlay/mutant/fetch_sprite_datum_from_name(accessory_name)
	if(sprite_datum?.custom_baked_icon)
		if(sprite_datum.name == accessory_name)
			return sprite_datum
		if(is_custom_accessory_name(accessory_name) && sprite_datum.custom_source_key == custom_accessory_key_from_name(accessory_name))
			return sprite_datum
	if(is_custom_accessory_name(accessory_name))
		// No DNA here to resolve the owner with; degrade instead of crashing.
		return fetch_default_sprite_datum()

	var/list/feature_list = get_global_feature_list()
	var/found = feature_list[accessory_name]
	if(found)
		return found

	// Already showing a custom variant: keep the art rather than rendering nothing. This is
	// the normal path for wings, whose open state lives in a different feature list that a
	// player-authored variant can never exist in.
	if(sprite_datum?.custom_baked_icon)
		return sprite_datum

	if(!length(feature_list))
		CRASH("External organ [type] returned no sprite datums from get_global_feature_list(), so no accessories could be found!")
	else if(accessory_name)
		CRASH("External organ [type] couldn't find sprite accessory [accessory_name]!")
	else
		CRASH("External organ [type] had fetch_sprite_datum called with a null accessory name!")

/**
 * Force every mutant overlay on `human` to re-resolve its sprite from DNA and redraw.
 *
 * Organ overlays only pick up `sprite_datum` when the organ is inserted, which is fine for a
 * fresh spawn but means a freshly painted custom sprite would not show up until something else
 * rebuilt the character. The preview needs it immediately.
 */
/proc/custom_accessory_refresh_appearance(mob/living/carbon/human/human)
	if(!istype(human) || isnull(human.dna))
		return FALSE
	var/refreshed = FALSE
	for(var/obj/item/bodypart/part as anything in human.bodyparts)
		for(var/datum/bodypart_overlay/mutant/overlay in part.bodypart_overlays)
			overlay.set_appearance_from_dna(human.dna)
			refreshed = TRUE

	if(refreshed && !(human.living_flags & STOP_OVERLAY_UPDATE_BODY_PARTS))
		human.icon_render_keys = list()
		human.update_body_parts()
	return refreshed

