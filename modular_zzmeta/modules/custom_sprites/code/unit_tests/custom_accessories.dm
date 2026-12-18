// The whole /datum/unit_test framework only exists in a UNIT_TESTS (or SPACEMAN_DMM) build,
// matching the #if wrapping code/modules/unit_tests/_unit_tests.dm's own test includes.
#if defined(UNIT_TESTS) || defined(SPACEMAN_DMM)

// _unit_tests.dm #undefs TEST_ASSERT/TEST_ASSERT_EQUAL/TEST_ASSERT_NOTEQUAL at the end of its
// include block, so out-of-tree test files can't use them. Local equivalents instead.
#define CA_ASSERT(condition, reason) if(!(condition)) { return Fail(reason, __FILE__, __LINE__) }
#define CA_ASSERT_EQUAL(actual, expected, reason) if((actual) != (expected)) { return Fail("[reason] - got '[actual]', expected '[expected]'", __FILE__, __LINE__) }
#define CA_ASSERT_NOTEQUAL(actual, expected, reason) if((actual) == (expected)) { return Fail("[reason] - both were '[actual]'", __FILE__, __LINE__) }
#define CA_ASSERT_NULL(actual, reason) if(!isnull(actual)) { return Fail("[reason] - got '[actual]'", __FILE__, __LINE__) }

/// A minimal, valid document: one render layer, one colour slot, 2x2, south only.
/// Deliberately tiny so failures are readable.
/proc/custom_accessory_test_document(name = "Test Ears", dirs = 1, width = 2, height = 2)
	var/datum/custom_accessory_document/document = new()
	document.ckey = "unit_test"
	document.feature_key = FEATURE_EARS
	document.icon_state = "mutant"
	document.name = name
	document.gender_specific = FALSE
	document.dirs = dirs
	document.width = width
	document.height = height
	document.color_layer_names = list("1" = "primary")
	document.create_output("ADJ", "primary", FALSE)
	document.regenerate_content_hash()
	return document

/datum/unit_test/custom_accessory_document_validation

/datum/unit_test/custom_accessory_document_validation/Run()
	var/datum/custom_accessory_document/document = custom_accessory_test_document()
	var/list/problems = document.validate()
	CA_ASSERT(!length(problems), "a well-formed document should validate, got: [json_encode(problems)]")

	// Oversized canvas.
	var/previous_width = document.width
	document.width = custom_accessories_max_canvas() + 1
	CA_ASSERT(length(document.validate()), "an oversized canvas should be rejected")
	document.width = previous_width

	// An invalid pixel colour.
	var/list/frame = document.find_output("ADJ", "primary")["data"]["[SOUTH]"][1]
	frame[1][1] = "#zzzzzzzz"
	CA_ASSERT(length(document.validate()), "an invalid pixel should be rejected")
	frame[1][1] = CUSTOM_ACCESSORY_TRANSPARENT

	// A colour slot that isn't declared.
	document.create_output("ADJ", "tertiary", FALSE)
	CA_ASSERT(length(document.validate()), "an undeclared colour slot should be rejected")

	// A missing direction.
	var/datum/custom_accessory_document/four_dir = custom_accessory_test_document("Test Four Dir", dirs = 4)
	CA_ASSERT(!length(four_dir.validate()), "a four-direction document should validate")
	var/list/four_dir_entry = four_dir.find_output("ADJ", "primary")
	four_dir_entry["data"] -= "[NORTH]"
	CA_ASSERT(length(four_dir.validate()), "a missing direction should be rejected")

/datum/unit_test/custom_accessory_document_json

/datum/unit_test/custom_accessory_document_json/Run()
	var/datum/custom_accessory_document/original = custom_accessory_test_document()
	original.generate_key()
	var/first_hash = original.regenerate_content_hash()

	var/datum/custom_accessory_document/loaded = new()
	CA_ASSERT(loaded.from_json(original.to_json()), "a serialised document should deserialise")
	CA_ASSERT_EQUAL(loaded.key, original.key, "the stable key must survive a round trip")
	CA_ASSERT_EQUAL(loaded.ckey, original.ckey, "the owner ckey must survive a round trip")
	CA_ASSERT_EQUAL(loaded.regenerate_content_hash(), first_hash, "the content hash must be stable across a round trip")
	CA_ASSERT(!length(loaded.validate()), "a round-tripped document must still validate")

	// Metadata only: must not invalidate the baked art.
	loaded.name = "A Completely Different Name"
	CA_ASSERT_EQUAL(loaded.regenerate_content_hash(), first_hash, "renaming must not change the content hash")

	// Pixels: must invalidate the baked art.
	var/list/entry = loaded.find_output("ADJ", "primary")
	entry["data"]["[SOUTH]"][1][1][1] = "#ff0000ff"
	CA_ASSERT_NOTEQUAL(loaded.regenerate_content_hash(), first_hash, "changing a pixel must change the content hash")

	// A document from a future version must be refused rather than guessed at.
	var/list/future = loaded.serialize()
	future["version"] = CUSTOM_ACCESSORY_DOCUMENT_VERSION + 1
	var/datum/custom_accessory_document/refused = new()
	CA_ASSERT(!refused.deserialize(future), "a document from a newer version must be refused")

	// Garbage must not throw.
	CA_ASSERT(!refused.from_json("this is not json {{{"), "malformed JSON must be refused, not error")

/datum/unit_test/custom_accessory_state_names

/datum/unit_test/custom_accessory_state_names/Run()
	var/datum/custom_accessory_document/document = custom_accessory_test_document()

	var/list/entry = document.find_output("ADJ", "primary")
	CA_ASSERT_EQUAL(document.build_state_name("m", entry), "m_ears_mutant_ADJ_primary", "single-gender matrixed state name")

	document.gender_specific = TRUE
	var/list/names = document.get_expected_state_names()
	CA_ASSERT_EQUAL(length(names), 2, "a gender-specific document bakes one state per gender")
	CA_ASSERT_EQUAL(names[1], "m_ears_mutant_ADJ_primary", "male state name")
	CA_ASSERT_EQUAL(names[2], "f_ears_mutant_ADJ_primary", "female state name")

	// Inner parts attach to the feature prefix, not to the layer suffix.
	document.has_inner = TRUE
	document.create_output("ADJ", null, TRUE)
	var/list/inner = document.find_output("ADJ", null, TRUE)
	CA_ASSERT_EQUAL(document.build_state_name("m", inner), "m_earsinner_mutant_ADJ", "inner parts attach to the prefix")
	CA_ASSERT(!length(document.validate()), "a document with an inner part should still validate")

/datum/unit_test/custom_accessory_bake

/// End-to-end bake: PNG -> DMI metadata -> /icon -> Insert per direction -> state validation.
/// Catches drift between our state-name plan and what actually ends up in the icon, which is
/// the failure mode that would otherwise silently reset a player's sprite at render time.
/datum/unit_test/custom_accessory_bake/Run()
	var/datum/sprite_accessory/seed = SSaccessories.sprite_accessories[FEATURE_EARS]["Cat"]
	CA_ASSERT(!isnull(seed), "the stock 'Cat' ears accessory should exist")

	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 4, width = 32, height = 32)
	CA_ASSERT(document.carry_metadata_from(seed), "metadata should carry from the seed accessory")
	document.regenerate_content_hash()

	var/list/problems = document.validate()
	CA_ASSERT(!length(problems), "a 32x32 four-direction document should validate: [json_encode(problems)]")

	var/icon/baked = GLOB.custom_accessory_registry.bake(document)
	CA_ASSERT(!isnull(baked), "baking a valid document should produce an icon")

	for(var/state_name in document.get_expected_state_names())
		CA_ASSERT(icon_exists(baked, state_name), "the baked icon is missing the state '[state_name]'")

	var/datum/sprite_accessory/accessory = GLOB.custom_accessory_registry.make_accessory(document, baked)
	CA_ASSERT(!isnull(accessory), "a custom accessory should be instantiable from the seed subtype")
	CA_ASSERT_EQUAL(accessory.icon_state, document.icon_state, "the accessory should take the document's icon_state")
	CA_ASSERT(accessory.custom_baked_icon == baked, "the baked icon should be stamped onto the accessory")
	CA_ASSERT(!accessory.use_custom_mod_icon, "a custom variant must never use MODsuit overlays")
	CA_ASSERT(accessory.factual, "a custom variant should count as a factual accessory so its colour pickers show")
	qdel(accessory)

/datum/unit_test/custom_accessory_resolution

/datum/unit_test/custom_accessory_resolution/Run()
	var/key = md5("unit test variant")
	var/marker = make_custom_accessory_name(key)

	CA_ASSERT(is_custom_accessory_name(marker), "a custom marker should be recognised")
	CA_ASSERT_EQUAL(custom_accessory_key_from_name(marker), key, "the key should round-trip through the marker")
	CA_ASSERT(!is_custom_accessory_name("Cat"), "a stock name must not look like a marker")
	CA_ASSERT_NULL(custom_accessory_key_from_name("Cat"), "a stock name has no key")

	// A custom variant is real art, so the colour/emissive pickers must stay available.
	CA_ASSERT(is_factual_sprite_accessory(FEATURE_EARS, marker), "a custom marker should count as factual")
	CA_ASSERT(is_factual_sprite_accessory(FEATURE_EARS, "Cat"), "a factual stock accessory should stay factual")
	CA_ASSERT(!is_factual_sprite_accessory(FEATURE_EARS, SPRITE_ACCESSORY_NONE), "the None accessory must not be factual")

	// Anything unusable degrades to null - callers fall back to the feature's blank accessory.
	CA_ASSERT_NULL(resolve_custom_accessory("unit_test", FEATURE_EARS, key), "an unknown variant should resolve to null")
	CA_ASSERT_NULL(resolve_custom_accessory(null, FEATURE_EARS, key), "a null ckey should resolve to null")
	CA_ASSERT_NULL(resolve_custom_accessory("unit_test", FEATURE_EARS, "../../etc/passwd"), "a path-ish key should be refused")
	CA_ASSERT_NULL(resolve_custom_accessory_for_dna(null, FEATURE_EARS, marker), "a marker with no DNA should resolve to null")

	clear_custom_accessory_libraries()

/datum/unit_test/custom_accessory_seeding

/// Seeding a variant from a real stock accessory, then validating it. This is the path a
/// player takes on "create my own", so a failure here is a broken create button.
/datum/unit_test/custom_accessory_seeding/Run()
	var/datum/sprite_accessory/seed = SSaccessories.sprite_accessories[FEATURE_EARS]["Cat"]
	CA_ASSERT(!isnull(seed), "the stock 'Cat' ears accessory should exist")

	var/datum/custom_accessory_document/document = new()
	document.ckey = "unit_test"
	document.feature_key = FEATURE_EARS
	document.name = "Seeded Ears"

	CA_ASSERT(document.seed_from_stock(seed), "a 32x32 stock accessory should be importable")
	CA_ASSERT(length(document.outputs), "seeding should produce at least one layer")
	CA_ASSERT_EQUAL(document.icon_state, seed.icon_state, "the seeded document should take the seed's icon_state")

	var/list/problems = document.validate()
	CA_ASSERT(!length(problems), "a seeded document should validate: [json_encode(problems)]")

	// The imported art must be a real sprite, not a blank canvas and not a solid block:
	// both visible pixels and preserved transparency matter.
	var/found_visible = FALSE
	var/found_transparent = FALSE
	for(var/list/entry as anything in document.outputs)
		for(var/row in entry["data"]["[SOUTH]"][1])
			for(var/pixel in row)
				if(pixel == CUSTOM_ACCESSORY_TRANSPARENT)
					found_transparent = TRUE
				else
					found_visible = TRUE
	CA_ASSERT(found_visible, "the imported art should contain at least one visible pixel")
	CA_ASSERT(found_transparent, "the import should preserve transparency")

	// And it must bake cleanly through the real pipeline.
	document.regenerate_content_hash()
	CA_ASSERT(!isnull(GLOB.custom_accessory_registry.bake(document)), "a seeded document should bake")

/datum/unit_test/custom_accessory_preference

/datum/unit_test/custom_accessory_preference/Run()
	CA_ASSERT(!isnull(get_sprite_accessory_preference_type(FEATURE_EARS)), "there should be a mutant_choice preference for ears")
	CA_ASSERT_NULL(get_sprite_accessory_preference_type("not_a_real_feature"), "an unknown feature should have no preference")

	CA_ASSERT_EQUAL(sanitize_custom_accessory_name("  <b>My Ears</b>  ", "fallback"), "My Ears", "names should be stripped and trimmed")
	CA_ASSERT_EQUAL(sanitize_custom_accessory_name("", "fallback"), "fallback", "an empty name should use the fallback")
	CA_ASSERT_EQUAL(sanitize_custom_accessory_name(null, "fallback"), "fallback", "a null name should use the fallback")
	CA_ASSERT_EQUAL(sanitize_custom_accessory_name("<script>x</script>", "fallback"), "x", "tag names must not survive stripping")
	CA_ASSERT_EQUAL(sanitize_custom_accessory_name("a\"b'c", "fallback"), "abc", "quote characters should be removed")

	// With no preferences there is no owner, so nothing can be owned.
	CA_ASSERT(!custom_accessory_is_owned(null, FEATURE_EARS, make_custom_accessory_name(md5("unit"))), "null preferences own nothing")

	clear_custom_accessory_libraries()

/datum/unit_test/custom_accessory_open_document

/// An open editor's document must shadow the saved copy for *every* consumer, which is what
/// makes the character preview show unsaved painting through the ordinary resolution path.
/datum/unit_test/custom_accessory_open_document/Run()
	var/test_ckey = "unit_test_open_document"
	var/datum/custom_accessory_library/library = get_custom_accessory_library(test_ckey)
	CA_ASSERT(!isnull(library), "a library should be available")

	var/datum/sprite_accessory/seed = SSaccessories.sprite_accessories[FEATURE_EARS]["Cat"]
	CA_ASSERT(!isnull(seed), "the stock 'Cat' ears accessory should exist")

	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 4, width = 32, height = 32)
	document.ckey = test_ckey
	CA_ASSERT(document.carry_metadata_from(seed), "metadata should carry from the seed")
	document.generate_key()
	CA_ASSERT(library.store_document(document), "the document should store")

	var/datum/sprite_accessory/saved = resolve_custom_accessory(test_ckey, FEATURE_EARS, document.key)
	CA_ASSERT(!isnull(saved), "the saved variant should resolve")
	CA_ASSERT(istext(saved.custom_source_hash), "the saved variant should carry its content hash")
	var/saved_hash = saved.custom_source_hash

	// Open it and paint a pixel in memory only.
	var/list/entry = document.outputs[1]
	var/list/frame = entry["data"]["[SOUTH]"][1]
	frame[1][1] = "#ff0000ff"
	document.regenerate_content_hash()
	library.open_document = document

	var/datum/sprite_accessory/live = resolve_custom_accessory(test_ckey, FEATURE_EARS, document.key)
	CA_ASSERT(!isnull(live), "the open variant should resolve")
	CA_ASSERT_NOTEQUAL(live.custom_source_hash, saved_hash, "the open document must shadow the saved one")
	// Resolving must not free the document the editor is holding: doing so leaves the session
	// pointing at a hollowed-out object and breaks every later edit, refresh and apply.
	CA_ASSERT(!QDELETED(document), "resolving must not qdel the open document")
	CA_ASSERT(islist(document.outputs), "the open document must keep its contents after resolving")

	// Closing the editor puts the saved version back.
	library.open_document = null
	var/datum/sprite_accessory/after = resolve_custom_accessory(test_ckey, FEATURE_EARS, document.key)
	CA_ASSERT_EQUAL(after?.custom_source_hash, saved_hash, "closing the editor must restore the saved variant")

	library.remove(document.key)
	clear_custom_accessory_libraries()

/datum/unit_test/custom_accessory_color_space

/// The colour space a variant may use is decided by its feature, not by the player: a mode is
/// only offered when the feature's own stock accessories use it. Ears are the test case, since
/// every real ear is tinted and only the "None" placeholder is untinted.
/datum/unit_test/custom_accessory_color_space/Run()
	var/list/ear_spaces = custom_accessory_feature_color_spaces(FEATURE_EARS)
	CA_ASSERT(ear_spaces["tinted"], "ears should be a tinted feature")
	CA_ASSERT(!ear_spaces["untinted"], "ears should have no untinted stock accessory")

	var/datum/sprite_accessory/seed = SSaccessories.sprite_accessories[FEATURE_EARS]["Cat"]
	CA_ASSERT(!isnull(seed), "the stock 'Cat' ears accessory should exist")

	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 4, width = 32, height = 32)
	CA_ASSERT(document.carry_metadata_from(seed), "metadata should carry from the seed")
	CA_ASSERT(document.is_greyscale(), "a Cat-derived ear should be tinted")
	CA_ASSERT(!document.can_switch_color_space(), "a tinted-only feature must not offer untinted")

	// The blank path borrows the feature's placeholder accessory, which is untinted even though
	// nothing real is; creating a variant must not leave it in an unsupported space.
	document.carry["color_src"] = null
	CA_ASSERT(!document.is_greyscale(), "sanity: the document was forced untinted")
	document.clamp_color_space_to_feature()
	CA_ASSERT(document.is_greyscale(), "a blank ears variant should be clamped into the tinted space")

/datum/unit_test/custom_accessory_colour_slots

/// A matrixed part can gain and lose colour slots, and every layer it declares must bake states
/// for every slot - a hole here means the renderer asks for a state that does not exist and the
/// whole part stops drawing.
/datum/unit_test/custom_accessory_colour_slots/Run()
	var/datum/sprite_accessory/seed = SSaccessories.sprite_accessories[FEATURE_EARS]["Cat"]
	CA_ASSERT(!isnull(seed), "the stock 'Cat' ears accessory should exist")

	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 1, width = 32, height = 32)
	CA_ASSERT(document.carry_metadata_from(seed), "metadata should carry from the seed")
	// Force the matrixed case this feature exercises: two slots to start with.
	document.carry["color_src"] = USE_MATRIXED_COLORS
	document.color_layer_names = list("1" = "primary", "2" = "secondary")
	document.outputs = list()
	document.create_output("ADJ", "primary", FALSE)
	document.create_output("ADJ", "secondary", FALSE)
	CA_ASSERT_EQUAL(document.get_colour_slot_count(), 2, "the document should declare two slots")
	CA_ASSERT(document.can_change_colour_slot_count(), "a matrixed part should allow changing the slot count")

	// Adding the third colour must give every render layer a surface for it.
	CA_ASSERT(document.set_colour_slot_count(3), "adding a third colour should succeed")
	CA_ASSERT_EQUAL(document.get_colour_slot_count(), 3, "the document should now declare three slots")
	CA_ASSERT(document.uses_colour_slots(), "a matrixed part addresses its art per slot")
	for(var/layer in document.get_render_layers())
		for(var/colour in GLOB.custom_accessory_color_slots)
			CA_ASSERT(!isnull(document.find_output(layer, colour)), "layer [layer] should have a [colour] surface")

	// The bake must cover exactly the states the renderer will ask for.
	document.regenerate_content_hash()
	CA_ASSERT(!length(document.validate()), "a three-colour document should validate: [json_encode(document.validate())]")
	var/icon/baked = GLOB.custom_accessory_registry.bake(document)
	CA_ASSERT(!isnull(baked), "a three-colour document should bake")
	for(var/state_name in document.get_expected_state_names())
		CA_ASSERT(icon_exists(baked, state_name), "the baked icon is missing '[state_name]'")

	var/datum/sprite_accessory/accessory = GLOB.custom_accessory_registry.make_accessory(document, baked)
	CA_ASSERT_EQUAL(length(accessory.color_layer_names), 3, "the accessory should advertise all three colours")
	CA_ASSERT_EQUAL(accessory.color_src, USE_MATRIXED_COLORS, "a multi-colour part must stay matrixed")
	qdel(accessory)

	// Painted art must not be silently discarded by shrinking the slot set.
	var/list/tertiary = document.find_output("ADJ", "tertiary")
	tertiary["data"]["[SOUTH]"][1][1][1] = "#ffffffff"
	CA_ASSERT(document.colour_slots_have_art(2), "the tertiary slot should register as painted")
	CA_ASSERT(!document.set_colour_slot_count(2), "removing a painted slot must be refused")
	CA_ASSERT_EQUAL(document.get_colour_slot_count(), 3, "a refused change must leave the slots alone")

	tertiary["data"]["[SOUTH]"][1][1][1] = CUSTOM_ACCESSORY_TRANSPARENT
	CA_ASSERT(document.set_colour_slot_count(1), "removing an empty slot should succeed")
	CA_ASSERT_EQUAL(document.get_colour_slot_count(), 1, "one slot should remain")
	CA_ASSERT(document.uses_colour_slots(), "a single-slot matrixed part still bakes _primary states")
	CA_ASSERT_EQUAL(document.carry["color_src"], USE_MATRIXED_COLORS, "it must not be demoted to one-colour addressing")

/datum/unit_test/custom_accessory_blank_colour_slots

/// A blank variant borrows the feature's placeholder accessory, which carries no colour states.
/// Left alone that declares zero slots, and the renderer draws nothing at all.
/datum/unit_test/custom_accessory_blank_colour_slots/Run()
	var/datum/sprite_accessory/seed = SSaccessories.sprite_accessories[FEATURE_EARS]["Cat"]
	CA_ASSERT(!isnull(seed), "the stock 'Cat' ears accessory should exist")

	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 1, width = 32, height = 32)
	CA_ASSERT(document.carry_metadata_from(seed), "metadata should carry from the seed")

	// Reproduce the blank path: matrixed, but with no colour states imported at all.
	document.carry["color_src"] = USE_MATRIXED_COLORS
	document.color_layer_names = list()
	document.outputs = list()
	// Whatever layers this seed actually uses - not a guessed one.
	var/list/layers = document.get_render_layers()
	CA_ASSERT(length(layers), "the seed should declare render layers")
	var/probe_layer = layers[1]
	document.create_output(probe_layer, null, FALSE)
	CA_ASSERT_EQUAL(document.get_colour_slot_count(), 0, "sanity: a fresh blank declares no slots")

	CA_ASSERT(document.ensure_colour_slots(), "a blank matrixed variant should gain a colour slot")
	CA_ASSERT_EQUAL(document.get_colour_slot_count(), 1, "it should end up with exactly one slot")
	CA_ASSERT_NULL(document.find_output(probe_layer, null), "the dead uncoloured surface should be dropped")
	CA_ASSERT(!isnull(document.find_output(probe_layer, "primary")), "a primary surface should exist instead")
	for(var/layer in layers)
		CA_ASSERT(!isnull(document.find_output(layer, "primary")), "layer [layer] should have a primary surface")

	document.regenerate_content_hash()
	CA_ASSERT(!length(document.validate()), "the repaired blank should validate: [json_encode(document.validate())]")
	var/icon/baked = GLOB.custom_accessory_registry.bake(document)
	CA_ASSERT(!isnull(baked), "the repaired blank should bake")
	CA_ASSERT(length(document.get_expected_state_names()), "it must expect at least one state")
	for(var/state_name in document.get_expected_state_names())
		CA_ASSERT(icon_exists(baked, state_name), "the baked icon is missing '[state_name]'")

/datum/unit_test/custom_accessory_canvas_resize

/// Resizing keeps the bottom-left corner fixed, because that is where BYOND starts drawing an
/// icon: growing adds space above and to the right, shrinking takes it away from there. Nothing
/// is rescaled, so the art keeps the position it renders at.
/datum/unit_test/custom_accessory_canvas_resize/Run()
	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 1, width = 32, height = 32)
	var/list/frame = document.find_output("ADJ", "primary")["data"]["[SOUTH]"][1]
	// Bottom-left pixel, and one a little above it, both in grid terms (row 1 = top).
	frame[32][1] = "#112233ff"
	frame[31][2] = "#445566ff"

	CA_ASSERT(document.resize_canvas(48, 48), "growing the canvas should work")
	CA_ASSERT_EQUAL(document.width, 48, "width should grow")
	CA_ASSERT_EQUAL(document.height, 48, "height should grow")
	frame = document.find_output("ADJ", "primary")["data"]["[SOUTH]"][1]
	CA_ASSERT_EQUAL(frame[48][1], "#112233ff", "the bottom-left pixel must stay on the bottom row")
	CA_ASSERT_EQUAL(frame[47][2], "#445566ff", "art should keep its distance from the bottom edge")
	CA_ASSERT_EQUAL(frame[1][1], CUSTOM_ACCESSORY_TRANSPARENT, "new space should be at the top")
	CA_ASSERT_EQUAL(frame[48][48], CUSTOM_ACCESSORY_TRANSPARENT, "new space should be to the right")

	CA_ASSERT(document.resize_canvas(32, 32), "shrinking the canvas should work")
	frame = document.find_output("ADJ", "primary")["data"]["[SOUTH]"][1]
	CA_ASSERT_EQUAL(length(frame), 32, "the frame should have 32 rows")
	CA_ASSERT_EQUAL(length(frame[1]), 32, "the frame should have 32 columns")
	CA_ASSERT_EQUAL(frame[32][1], "#112233ff", "cropping must keep the bottom-left pixel")
	CA_ASSERT_EQUAL(frame[31][2], "#445566ff", "cropping must keep the art above it")

	// Requests outside the allowed range are clamped, not rejected.
	CA_ASSERT(document.resize_canvas(custom_accessories_max_canvas() + 100, 200), "an oversized request should clamp")
	CA_ASSERT_EQUAL(document.width, custom_accessories_max_canvas(), "width should clamp to the cap")
	CA_ASSERT_EQUAL(document.height, custom_accessories_max_canvas(), "height should clamp to the cap")
	CA_ASSERT(document.resize_canvas(1, 1), "an undersized request should clamp rather than fail")
	CA_ASSERT_EQUAL(document.width, CUSTOM_ACCESSORY_MIN_CANVAS, "width should clamp to the floor")
	CA_ASSERT_EQUAL(CUSTOM_ACCESSORY_MIN_CANVAS, 32, "the floor should be one tile, since the icon is drawn from its bottom-left")
	CA_ASSERT(!document.resize_canvas(document.width, document.height), "a no-op resize should report no change")

	// Dimensions drive centre_image(); ones that were just the canvas size must follow it.
	var/datum/custom_accessory_document/centred = custom_accessory_test_document(dirs = 1, width = 32, height = 32)
	centred.carry["dimension_x"] = 32
	centred.carry["dimension_y"] = 32
	CA_ASSERT(centred.resize_canvas(48, 48), "resize should work")
	CA_ASSERT_EQUAL(centred.carry["dimension_x"], 48, "derived width should follow the canvas")
	CA_ASSERT_EQUAL(centred.carry["dimension_y"], 48, "derived height should follow the canvas")

	// An explicitly wider part (a taur tail, say) must not have its dimensions rewritten.
	var/datum/custom_accessory_document/wide = custom_accessory_test_document(dirs = 1, width = 32, height = 32)
	// Dimensions that do NOT match the canvas are explicitly set by the subtype and must survive;
	// only ones that merely mirrored the canvas follow a resize.
	wide.carry["dimension_x"] = 64
	wide.carry["dimension_y"] = 24
	CA_ASSERT(wide.resize_canvas(32, 48), "resize should work")
	CA_ASSERT_EQUAL(wide.carry["dimension_x"], 64, "an explicit width must be preserved")
	CA_ASSERT_EQUAL(wide.carry["dimension_y"], 24, "an explicit height must be preserved")

/// Delete every file in one owner's library, so a test starts from a known-empty library even
/// if a previous run died halfway through.
/proc/custom_accessory_test_purge_directory(ckey)
	var/directory = custom_accessory_admin_directory(ckey)
	var/list/files = flist("[directory]/")
	if(!islist(files))
		return FALSE
	for(var/file in files)
		fdel("[directory]/[file]")
	return TRUE

/datum/unit_test/custom_accessory_admin_wipe

/// The admin tooling reads the on-disk index directly (so it works for offline players) and its
/// wipe has to remove both the index entry and the document file, and drop the baked icon.
/datum/unit_test/custom_accessory_admin_wipe/Run()
	var/test_ckey = "unit_test_admin_wipe"
	clear_custom_accessory_libraries()
	custom_accessory_test_purge_directory(test_ckey)
	var/datum/custom_accessory_library/library = get_custom_accessory_library(test_ckey)
	CA_ASSERT(!isnull(library), "a library should be available")

	var/datum/sprite_accessory/seed = SSaccessories.sprite_accessories[FEATURE_EARS]["Cat"]
	CA_ASSERT(!isnull(seed), "the stock 'Cat' ears accessory should exist")

	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 1, width = 32, height = 32)
	document.ckey = test_ckey
	CA_ASSERT(document.carry_metadata_from(seed), "metadata should carry from the seed")
	document.generate_key()
	CA_ASSERT(library.store_document(document), "the document should store")
	var/variant_key = document.key
	var/document_path = library.document_path(variant_key)
	CA_ASSERT(fexists(document_path), "the document file should exist on disk")

	// The admin view finds the owner by walking the save layout, without the library cache.
	var/list/owner_dirs = custom_accessory_admin_owner_dirs()
	CA_ASSERT(owner_dirs[test_ckey], "the owner should be discovered on disk")
	var/list/index = custom_accessory_admin_read_index(owner_dirs[test_ckey])
	CA_ASSERT(islist(index), "the index should be readable")
	CA_ASSERT(islist(index[variant_key]), "the variant should appear in the index")
	var/baked_hash = index[variant_key]["content_hash"]

	var/datum/custom_accessories_manager/manager = new()
	var/list/rows = manager.build_rows()
	var/list/row
	for(var/list/candidate as anything in rows)
		if(candidate["ckey"] == test_ckey)
			row = candidate
			break
	CA_ASSERT(!isnull(row), "the owner should have a row")
	CA_ASSERT_EQUAL(row["count"], 1, "the row should count one variant")

	// Wipe it.
	CA_ASSERT(manager.wipe_variant(test_ckey, variant_key, null), "wiping should succeed")
	CA_ASSERT(!fexists(document_path), "the document file should be gone")
	CA_ASSERT(!islist(custom_accessory_admin_read_index(custom_accessory_admin_directory(test_ckey))?[variant_key]), "the index entry should be gone")
	CA_ASSERT_NULL(resolve_custom_accessory(test_ckey, FEATURE_EARS, variant_key), "a wiped variant must no longer resolve")

	// The baked icon cache must not keep serving the deleted art.
	if(istext(baked_hash))
		CA_ASSERT_NULL(GLOB.custom_accessory_registry.cache[baked_hash], "the baked icon should have been forgotten")

	// Orphan collection removes stray documents the index does not reference.
	var/orphan_path = "[library.directory]/[md5("orphan")].json"
	rustg_file_write("{}", orphan_path)
	CA_ASSERT(fexists(orphan_path), "the orphan file should exist")
	CA_ASSERT(manager.collect_garbage(test_ckey, null), "orphan collection should report work done")
	CA_ASSERT(!fexists(orphan_path), "the orphan file should be deleted")

	qdel(manager)
	clear_custom_accessory_libraries()

/datum/unit_test/custom_accessory_genital_features

/// The genital family (breasts, butt, belly, ...) is a different preference hierarchy from
/// mutant parts but stores the same mutant_bodyparts name and renders through the same overlay,
/// so it must be discoverable and accept custom markers identically.
/datum/unit_test/custom_accessory_genital_features/Run()
	var/genital_pref_type = get_sprite_accessory_preference_type(ORGAN_SLOT_BREASTS)
	CA_ASSERT(!isnull(genital_pref_type), "breasts should have a preference")
	var/datum/preference/choiced/genital/genital_preference = GLOB.preference_entries[genital_pref_type]
	CA_ASSERT(istype(genital_preference), "it should be a genital preference, not a mutant_choice")
	// Genital stock art is named from runtime size/arousal (`m_breasts_7_FRONT`), so our naming
	// cannot address it - seeding from a stock part is impossible.
	CA_ASSERT(!custom_accessory_feature_is_renderable(ORGAN_SLOT_BREASTS), "genital stock art is not addressable")
	// But custom genital variants bake their own fixed suffixes, so they ARE editable.
	CA_ASSERT(custom_accessory_preference_is_customisable(genital_preference), "genitals should be offered via fixed states")
	// The ones without an on-mob form stay out.
	CA_ASSERT_NULL(get_custom_accessory_state_suffixes(ORGAN_SLOT_ANUS), "anus should stay excluded")
	CA_ASSERT_EQUAL(genital_preference.get_custom_feature_key(), ORGAN_SLOT_BREASTS, "the feature key should be the organ slot")
	CA_ASSERT(ispath(genital_preference.get_custom_default_accessory_type()), "a blank variant needs a default accessory to borrow structure from")
	CA_ASSERT(istext(genital_preference.get_custom_feature_display_name()), "the feature needs a display name")

	// Mutant parts must keep working through the same generic path.
	var/mutant_pref_type = get_sprite_accessory_preference_type(FEATURE_EARS)
	var/datum/preference/choiced/mutant_choice/mutant_preference = GLOB.preference_entries[mutant_pref_type]
	CA_ASSERT(custom_accessory_preference_is_customisable(mutant_preference), "mutant parts should still be customisable")
	CA_ASSERT(custom_accessory_feature_is_renderable(FEATURE_EARS), "ears art should be addressable")
	CA_ASSERT(!custom_accessory_feature_is_renderable("not_a_real_feature"), "an unknown feature is not renderable")

	// A preference that is not a body part must never be offered as one.
	for(var/preference_type in GLOB.preference_entries)
		var/datum/preference/preference = GLOB.preference_entries[preference_type]
		if(istype(preference, /datum/preference/choiced/species))
			CA_ASSERT(!custom_accessory_preference_is_customisable(preference), "species must not be customisable")
			break

	// A marker owned by this ckey deserialises unchanged, for a genital feature too.
	var/test_ckey = "unit_test_genital"
	clear_custom_accessory_libraries()
	custom_accessory_test_purge_directory(test_ckey)
	var/datum/custom_accessory_library/library = get_custom_accessory_library(test_ckey)
	CA_ASSERT(!isnull(library), "a library should be available")

	var/datum/sprite_accessory/seed = SSaccessories.sprite_accessories[ORGAN_SLOT_BREASTS]?["Pair"]
	CA_ASSERT(!isnull(seed), "the stock 'Pair' breasts accessory should exist")

	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 1, width = 32, height = 32)
	document.ckey = test_ckey
	document.feature_key = ORGAN_SLOT_BREASTS
	CA_ASSERT(document.carry_metadata_from(seed), "metadata should carry from the seed")
	document.generate_key()
	CA_ASSERT(library.store_document(document), "the document should store")
	var/marker = make_custom_accessory_name(document.key)

	CA_ASSERT(!custom_accessory_is_owned(null, ORGAN_SLOT_BREASTS, marker), "ownership needs preferences, so nothing is owned without them")
	CA_ASSERT(is_custom_accessory_name(marker), "the marker should be well formed")

	// Resolution: the same resolver the genital organ now calls.
	var/datum/sprite_accessory/resolved = resolve_custom_accessory(test_ckey, ORGAN_SLOT_BREASTS, document.key)
	CA_ASSERT(!isnull(resolved), "a stored genital variant should resolve")
	CA_ASSERT_EQUAL(resolved.custom_source_key, document.key, "it should be the variant we stored")

	custom_accessory_test_purge_directory(test_ckey)
	clear_custom_accessory_libraries()

/datum/unit_test/custom_accessory_arousal_states

/// Genital features key their stock states off runtime size/arousal, so custom variants bake
/// fixed suffixes instead. The aroused form must be a real second state in the baked icon, and
/// both genders must exist because the renderer picks the prefix from the limb.
/datum/unit_test/custom_accessory_arousal_states/Run()
	CA_ASSERT_EQUAL(length(get_custom_accessory_state_suffixes(ORGAN_SLOT_VAGINA)), 2, "vagina should offer a normal and an aroused state")
	// Penis adds a sheathed state, which is what hides the art inside a sheath or slit. Left blank
	// by default, so a freshly created custom penis is hidden when sheathed instead of drawing
	// through the sheath.
	var/list/penis_states = get_custom_accessory_state_suffixes(ORGAN_SLOT_PENIS)
	CA_ASSERT_EQUAL(length(penis_states), 3, "penis should offer normal, aroused and sheathed states")
	CA_ASSERT_EQUAL(penis_states[3], "custom_sheathed", "the third state should be the sheathed form")
	CA_ASSERT_EQUAL(length(get_custom_accessory_state_suffixes(ORGAN_SLOT_BREASTS)), 1, "breasts should offer a single state")
	CA_ASSERT_NULL(get_custom_accessory_state_suffixes(ORGAN_SLOT_ANUS), "anus is deliberately not customisable")
	CA_ASSERT_NULL(get_custom_accessory_state_suffixes(ORGAN_SLOT_WOMB), "womb is deliberately not customisable")

	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 1, width = 32, height = 32)
	document.feature_key = ORGAN_SLOT_VAGINA
	document.icon_state = "custom"
	document.state_suffixes = list("custom", "custom_aroused")
	document.gender_specific = TRUE
	document.color_layer_names = list("1" = "primary")
	document.outputs = list()
	CA_ASSERT(document.create_blank_outputs(), "blank outputs should be created")
	CA_ASSERT_EQUAL(document.get_state_count(), 2, "the document should declare two states")
	CA_ASSERT(document.has_multiple_states(), "two states means multiple")

	// One surface per state, per gender, for the layer and colour slot.
	document.regenerate_content_hash()
	CA_ASSERT(!length(document.validate()), "a two-state document should validate: [json_encode(document.validate())]")

	var/icon/baked = GLOB.custom_accessory_registry.bake(document)
	CA_ASSERT(!isnull(baked), "a two-state document should bake")
	for(var/state_name in document.get_expected_state_names())
		CA_ASSERT(icon_exists(baked, state_name), "the baked icon is missing '[state_name]'")

	// Exact names the renderer will ask for: m_/f_ + key + suffix + layer + colour.
	CA_ASSERT(icon_exists(baked, "m_vagina_custom_ADJ_primary"), "the unaroused male state should exist")
	CA_ASSERT(icon_exists(baked, "m_vagina_custom_aroused_ADJ_primary"), "the aroused male state should exist")
	CA_ASSERT(icon_exists(baked, "f_vagina_custom_ind_ADJ_primary") || icon_exists(baked, "f_vagina_custom_ADJ_primary"), "the female state should exist")

	var/datum/sprite_accessory/accessory = GLOB.custom_accessory_registry.make_accessory(document, baked)
	CA_ASSERT(!isnull(accessory), "the accessory should instantiate")
	CA_ASSERT_EQUAL(length(accessory.custom_state_suffixes), 2, "the accessory should advertise both states")
	qdel(accessory)

	// A fresh variant has nothing drawn, which is what "cancel discards it" keys on.
	CA_ASSERT(!document.has_any_art(), "blank outputs must not count as art")
	document.outputs[1]["data"]["[SOUTH]"][1][1][1] = "#ffffffff"
	CA_ASSERT(document.has_any_art(), "a single painted pixel must count as art")

/datum/unit_test/custom_accessory_genital_seeding

/// Genital stock art is named `m_<key>_<type>_<size>_<layer>`, so exact-name import fails. Falling
/// back to the largest matching state gives the player real art to edit instead of an empty canvas.
/datum/unit_test/custom_accessory_genital_seeding/Run()
	var/datum/sprite_accessory/seed = SSaccessories.sprite_accessories[ORGAN_SLOT_BREASTS]?["Pair"]
	CA_ASSERT(!isnull(seed), "the stock 'Pair' breasts accessory should exist")

	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 1, width = 32, height = 32)
	document.feature_key = ORGAN_SLOT_BREASTS
	document.state_suffixes = list("custom")
	document.outputs = list()
	document.color_layer_names = list()
	document.gender_specific = TRUE

	CA_ASSERT(document.seed_from_stock(seed), "seeding should fall back to a representative state")
	CA_ASSERT_EQUAL(document.icon_state, seed.icon_state, "seeding carries the seed's icon_state")
	document.icon_state = "custom"
	CA_ASSERT(!length(document.validate()), "the seeded document should validate: [json_encode(document.validate())]")
	CA_ASSERT(document.has_any_art(), "the imported stock art must not be empty")

	var/icon/baked = GLOB.custom_accessory_registry.bake(document)
	CA_ASSERT(!isnull(baked), "the seeded document should bake")
	for(var/state_name in document.get_expected_state_names())
		CA_ASSERT(icon_exists(baked, state_name), "the baked icon is missing '[state_name]'")

	// Every genital organ must import something: each was blank before the representative-state
	// fallback, and the prefix has to include the seed's own type or the match lands on a
	// different shape entirely (breasts: "sextuple" instead of "pair").
	for(var/feature_key in list(ORGAN_SLOT_BREASTS, ORGAN_SLOT_TESTICLES, ORGAN_SLOT_VAGINA, ORGAN_SLOT_PENIS))
		var/list/list_of = SSaccessories.sprite_accessories[feature_key]
		CA_ASSERT(islist(list_of), "[feature_key] should have a sprite list")
		// Every factual variant, not just the first: penis types are named inconsistently
		// (`m_penis_human_1_0_FRONT` vs `m_penis_tapered_3_0_FRONT_primary`), so one sample hid the
		// colour-suffixed ones import blank.
		var/checked = 0
		for(var/name in list_of)
			var/datum/sprite_accessory/probe = list_of[name]
			if(!istype(probe) || !probe.factual || isnull(probe.icon))
				continue
			if(probe.icon_state == SPRITE_ACCESSORY_NONE)
				continue
			checked++
			if(checked > 6)
				break
			var/datum/custom_accessory_document/probed = custom_accessory_test_document(dirs = 1, width = 32, height = 32)
			probed.feature_key = feature_key
			probed.state_suffixes = get_custom_accessory_state_suffixes(feature_key)
			probed.outputs = list()
			probed.color_layer_names = list()
			CA_ASSERT(probed.seed_from_stock(probe), "seeding [feature_key] from '[probe.name]' should import art")
			CA_ASSERT(probed.has_any_art(), "seeding [feature_key] from '[probe.name]' must not produce an empty canvas")
			if(feature_key == ORGAN_SLOT_VAGINA)
				// The vagina's second state is the aroused form, imported from the stock `<type>_1` art.
				var/aroused_art = FALSE
				for(var/list/entry as anything in probed.outputs)
					if(entry["state"] == "custom_aroused" && probed.output_has_art(entry))
						aroused_art = TRUE
				CA_ASSERT(aroused_art, "the vagina's aroused state should be imported from the stock art")
		CA_ASSERT(checked > 0, "[feature_key] should have a factual accessory with art")

	// Seeding imports the seed's own render layers, so the baked states are its layers, not the
	// test document's placeholder one.
	CA_ASSERT(icon_exists(baked, "m_breasts_custom_FRONT"), "the custom state name should be baked, not the stock one")
	CA_ASSERT_EQUAL(document.feature_key, ORGAN_SLOT_BREASTS, "seeding must not change the feature key away from the overlay's")

/datum/unit_test/custom_accessory_flat_naming

/// Hair-family art is addressed by one state per icon (`hair_bedhead`), tinted as a whole, with no
/// layer or colour token - a different naming style from mutant parts.
/datum/unit_test/custom_accessory_flat_naming/Run()
	var/datum/sprite_accessory/seed
	for(var/name in SSaccessories.hairstyles_list)
		var/datum/sprite_accessory/candidate = SSaccessories.hairstyles_list[name]
		if(istype(candidate) && !isnull(candidate.icon) && length(candidate.icon_state) && candidate.icon_state != SPRITE_ACCESSORY_NONE)
			seed = candidate
			break
	CA_ASSERT(!isnull(seed), "there should be a stock hairstyle with art")

	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 4, width = 32, height = 32)
	document.feature_key = "hair"
	document.state_naming = CUSTOM_ACCESSORY_NAMING_FLAT
	document.icon_state = seed.icon_state
	document.outputs = list()
	document.color_layer_names = list()

	CA_ASSERT(document.seed_from_stock(seed), "hair art should import through the flat path")
	CA_ASSERT(document.has_any_art(), "the imported hair must not be empty")

	// The state name is the accessory's own, with no prefix/layer/colour decoration.
	var/list/expected = document.get_expected_state_names()
	CA_ASSERT_EQUAL(length(expected), 1, "flat art bakes exactly one state: [json_encode(expected)]")
	CA_ASSERT_EQUAL(expected[1], seed.icon_state, "the state should be named after the accessory")

	document.regenerate_content_hash()
	CA_ASSERT(!length(document.validate()), "a flat document should validate: [json_encode(document.validate())]")

	var/icon/baked = GLOB.custom_accessory_registry.bake(document)
	CA_ASSERT(!isnull(baked), "a flat document should bake")
	CA_ASSERT(icon_exists(baked, seed.icon_state), "the baked icon should carry the accessory's state")
	CA_ASSERT(!icon_exists(baked, "m_[seed.icon_state]"), "flat art must not gain a mutant-style prefix")

	// Round-trips through JSON: the naming style is part of the render source.
	var/datum/custom_accessory_document/loaded = new()
	CA_ASSERT(loaded.from_json(document.to_json()), "a flat document should round-trip")
	CA_ASSERT_EQUAL(loaded.state_naming, CUSTOM_ACCESSORY_NAMING_FLAT, "the naming style should survive serialisation")
	CA_ASSERT_EQUAL(loaded.get_expected_state_names()[1], seed.icon_state, "and so should the state name")

/datum/unit_test/custom_accessory_mirror

/// Mirroring one side onto the other copies its pixels across with a horizontal flip, and only
/// the target side is replaced. The flip is where an off-by-one hides: mapping column x to
/// `width - x` instead of `width + 1 - x` shifts every pixel by one and drops the edge column.
/datum/unit_test/custom_accessory_mirror/Run()
	// A pure flip, on an asymmetric grid so a shifted result cannot pass by symmetry.
	var/list/grid = list(
		list("#010000ff", "#020000ff", "#030000ff"),
		list("#040000ff", "#050000ff", "#060000ff"),
	)
	var/list/flipped = custom_accessory_flip_frame(grid)
	CA_ASSERT(!isnull(flipped), "a frame should flip")
	CA_ASSERT_EQUAL(length(flipped), 2, "flipping must keep the row count")
	CA_ASSERT_EQUAL(flipped[1][1], "#030000ff", "the first column should become the last")
	CA_ASSERT_EQUAL(flipped[1][3], "#010000ff", "the last column should become the first")
	CA_ASSERT_EQUAL(flipped[2][2], "#050000ff", "the middle column must not move")

	// The editor command itself, through a real four-direction workspace session.
	var/datum/custom_accessory_document/document = custom_accessory_test_document(dirs = 4, width = 32, height = 32)
	var/datum/preference_middleware/custom_accessories/middleware = new()
	middleware.editing_document = document
	CA_ASSERT(middleware.build_workspace(), "the workspace should build from a four-direction document")

	// Paint the bottom-left pixel of the west view, where a stroke would put it.
	var/list/west_frame = middleware.editing_workspace.layers[1]["data"]["[WEST]"]
	CA_ASSERT(islist(west_frame), "a four-direction workspace should carry a west frame")
	west_frame[32][1] = "#ff0000ff"

	CA_ASSERT(middleware.mirror_dirs(list("dir" = WEST), null), "mirroring west onto east should succeed")

	var/list/east_frame = document.find_output("ADJ", "primary")["data"]["[EAST]"][1]
	CA_ASSERT_EQUAL(east_frame[32][32], "#ff0000ff", "west's bottom-left pixel should land on east's bottom-right")
	CA_ASSERT_EQUAL(east_frame[32][1], CUSTOM_ACCESSORY_TRANSPARENT, "the flip must not smear the pixel to the wrong column")
	CA_ASSERT_EQUAL(document.find_output("ADJ", "primary")["data"]["[WEST]"][1][32][1], "#ff0000ff", "the source side must be left alone")

	// And vice versa: painting east and mirroring back puts it on west at the flipped column.
	middleware.editing_workspace.layers[1]["data"]["[EAST]"][1][5] = "#00ff00ff"
	CA_ASSERT(middleware.mirror_dirs(list("dir" = EAST), null), "mirroring east onto west should succeed")
	CA_ASSERT_EQUAL(document.find_output("ADJ", "primary")["data"]["[WEST]"][1][1][28], "#00ff00ff", "east's pixel should mirror back onto west")

	// A one-direction sprite has neither view, so the command must refuse without painting.
	var/datum/custom_accessory_document/one_dir = custom_accessory_test_document(dirs = 1, width = 32, height = 32)
	var/datum/preference_middleware/custom_accessories/single = new()
	single.editing_document = one_dir
	CA_ASSERT(single.build_workspace(), "the workspace should build")
	single.mirror_dirs(list("dir" = WEST), null)
	CA_ASSERT(!one_dir.has_any_art(), "mirroring a one-direction sprite must not paint anything")

#undef CA_ASSERT
#undef CA_ASSERT_EQUAL
#undef CA_ASSERT_NOTEQUAL
#undef CA_ASSERT_NULL

#endif
