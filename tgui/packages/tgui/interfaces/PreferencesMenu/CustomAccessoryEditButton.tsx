// THIS IS A METATSTRUCT (modular_zzmeta) UI FILE
//
// The "one button per feature" entry point into the sprite editor: it sits next to a mutant
// part's own dropdown, so players find the editor where they pick the part instead of having
// to know about the Sprites page. The variant *list* deliberately stays on the Sprites page -
// this is only "edit what I have selected", which keeps the shared feature-dropdown machinery
// untouched.
//
// Selecting and creating both happen server-side and are followed by `openCustomAccessory`,
// so the editor opens wherever this button was clicked; `CharacterPreferences/index.tsx`
// swaps the page body for the editor when the session exists.
import { useBackend } from 'tgui/backend';
import { Button } from 'tgui-core/components';

import type { PreferencesMenuData } from './types';

const MARKER_PREFIX = 'custom:';

type CustomAccessoryEditButtonProps = {
  /** TGUI feature id of the row (the preference's savefile key), e.g. `feature_ears`. */
  featureId: string;
};

export const CustomAccessoryEditButton = (
  props: CustomAccessoryEditButtonProps,
) => {
  const { act, data } = useBackend<PreferencesMenuData>();

  // Nothing to show for rows that are not customisable, so this is safe to drop next to
  // every preference.
  const feature = (data.custom_accessory_features ?? []).find(
    (entry) => entry.preferenceKey === props.featureId,
  );

  if (!feature) {
    return null;
  }

  const current = feature.current ?? '';
  const isCustom = current.startsWith(MARKER_PREFIX);

  return (
    <Button
      // Match the dropdown it sits beside (tgui-core Dropdown is 22px tall; a bare
      // icon-only Button is only 1.667em). Height AND line-height must agree: the content
      // is a single line box, so a shorter line-height pins the icon to the top. Width is
      // left alone so the icon's own symmetric margins centre it - an icon-only button has
      // `padding: 0` (`.Button--empty.Button--hasIcon`).
      height="22px"
      lineHeight="22px"
      color={isCustom ? 'green' : undefined}
      icon={isCustom ? 'pencil' : 'palette'}
      tooltip={
        isCustom
          ? 'Open this sprite in the editor'
          : 'Create a custom variant of this part'
      }
      tooltipPosition="top"
      onClick={() => {
        if (isCustom) {
          act('editCustomAccessory', {
            key: current.slice(MARKER_PREFIX.length),
          });
          return;
        }

        // Seed from the current selection when it is usable; a blank/"None" selection has no
        // seed, which the server reads as "start from a blank canvas".
        act('createCustomAccessory', {
          feature: feature.key,
          seed: feature.seed ?? undefined,
          name: `${feature.name} (custom)`,
        });
      }}
    >
    </Button>
  );
};
