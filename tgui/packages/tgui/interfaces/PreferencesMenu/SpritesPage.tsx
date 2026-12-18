// THIS IS A METATSTRUCT (modular_zzmeta) UI FILE
import { useState } from 'react';
import { useBackend } from 'tgui/backend';
import { Box, Button, Input, NoticeBox, Section, Stack } from 'tgui-core/components';
import { CharacterPreview } from '../common/CharacterPreview';
import type { CustomAccessoryVariant } from './customAccessories';
import { createSetPreference, type PreferencesMenuData } from './types';

const MARKER_PREFIX = 'custom:';

const isCustomMarker = (value: string | undefined): boolean =>
  !!value && value.startsWith(MARKER_PREFIX);

const markerFor = (key: string): string => `${MARKER_PREFIX}${key}`;

export const SpritesPage = () => {
  const { act, data } = useBackend<PreferencesMenuData>();
  const features = data.custom_accessory_features ?? [];
  const limits = data.custom_accessory_limits;

  const [renaming, setRenaming] = useState<string | null>(null);
  const [renameText, setRenameText] = useState('');
  const [deleting, setDeleting] = useState<CustomAccessoryVariant | null>(null);

  // The editor itself is rendered by CharacterPreferences when a session exists, so that it is
  // reachable from any page (each feature row has its own button).
  if (!features.length) {
    return (
      <NoticeBox>
        No customisable parts are available for this character. This may mean the
        server has sprite editing disabled, or your species has no mutant parts.
      </NoticeBox>
    );
  }

  const totalVariants = features.reduce(
    (sum, feature) => sum + feature.variants.length,
    0,
  );
  const atVariantCap = !!limits && totalVariants >= limits.maxVariants;

  const startRename = (variant: CustomAccessoryVariant) => {
    setRenaming(variant.key);
    setRenameText(variant.name);
  };

  const submitRename = (variant: CustomAccessoryVariant) => {
    const name = renameText.trim();
    if (!name) {
      return;
    }
    act('renameCustomAccessory', { key: variant.key, name });
    setRenaming(null);
  };

  return (
    <Stack vertical fill>
      {!!deleting && (
        <Stack.Item>
          <NoticeBox danger>
            <Stack align="center">
              <Stack.Item grow>
                Delete <b>{deleting.name}</b>? Any character using this variant
                reverts to the part it replaced (or that part&apos;s default if
                there is nothing to go back to). This cannot be undone.
              </Stack.Item>
              <Stack.Item>
                <Button onClick={() => setDeleting(null)}>Cancel</Button>
              </Stack.Item>
              <Stack.Item>
                <Button
                  color="bad"
                  onClick={() => {
                    act('deleteCustomAccessory', { key: deleting.key });
                    setDeleting(null);
                  }}
                >
                  Delete
                </Button>
              </Stack.Item>
            </Stack>
          </NoticeBox>
        </Stack.Item>
      )}
      {!!data.custom_accessory_message && (
        <Stack.Item>
          <NoticeBox danger>
            <Stack align="center">
              <Stack.Item grow>{data.custom_accessory_message}</Stack.Item>
              <Stack.Item>
                <Button onClick={() => act('dismissCustomAccessoryMessage')}>
                  Dismiss
                </Button>
              </Stack.Item>
            </Stack>
          </NoticeBox>
        </Stack.Item>
      )}
      <Stack.Item>
        <Section
          title="Custom sprites"
          buttons={
            <Box color={atVariantCap ? 'bad' : 'label'}>
              {totalVariants}
              {limits ? ` / ${limits.maxVariants}` : ''} custom sprites
            </Box>
          }
        >
          <Box color="label">
            Edit any of your parts pixel by pixel. Your edit only shows on your own
            character, and persists across respawns. Painting is done in greyscale:
            the game applies your part colour afterwards, so the live preview is the
            accurate one.
          </Box>
        </Section>
      </Stack.Item>

      <Stack.Item grow overflow="auto">
        <Stack fill>
          <Stack.Item grow>
            <Stack vertical>
              {features.map((feature) => {
                const currentVariant = feature.variants.find(
                  (variant) => markerFor(variant.key) === feature.current,
                );
                const currentLabel = isCustomMarker(feature.current)
                  ? (currentVariant?.name ?? '(deleted)')
                  : feature.current;
                return (
                  <Stack.Item key={feature.key}>
                    <Section
                      title={feature.name}
                      buttons={
                        // Always a blank canvas here: this page is a library view, and the
                        // selection it would otherwise seed from belongs to the character page.
                        // "Start from what I have selected" lives on that page's own button.
                        <Button
                          icon="plus"
                          disabled={atVariantCap}
                          tooltip={
                            atVariantCap
                              ? 'You have reached your variant limit'
                              : `Start a new ${feature.name.toLowerCase()} from a blank canvas`
                          }
                          onClick={() =>
                            act('createCustomAccessory', {
                              feature: feature.key,
                              name: `${feature.name} (custom)`,
                            })
                          }
                        >
                          Create
                        </Button>
                      }
                    >
                      <Box color="label" mb={1}>
                        Currently: <b>{currentLabel}</b>
                      </Box>

                      {!feature.variants.length && (
                        <Box color="label" mb={1}>
                          You have no custom variants for this part yet.
                        </Box>
                      )}

                      {feature.variants.map((variant) => {
                        const selected =
                          feature.current === markerFor(variant.key);
                        return (
                          <Stack key={variant.key} align="center" mb={0.5}>
                            <Stack.Item grow>
                              {renaming === variant.key ? (
                                <Input
                                  fluid
                                  autoFocus
                                  maxLength={32}
                                  value={renameText}
                                  onChange={setRenameText}
                                  onEnter={() => submitRename(variant)}
                                  onEscape={() => setRenaming(null)}
                                />
                              ) : (
                                <Button
                                  fluid
                                  selected={selected}
                                  ellipsis
                                  onClick={() =>
                                    createSetPreference(
                                      act,
                                      feature.preferenceKey,
                                    )(markerFor(variant.key))
                                  }
                                  tooltip={
                                    selected
                                      ? 'Currently in use'
                                      : 'Use this variant'
                                  }
                                >
                                  {variant.name}
                                </Button>
                              )}
                            </Stack.Item>
                            {renaming === variant.key ? (
                              <>
                                <Stack.Item>
                                  <Button
                                    icon="check"
                                    color="good"
                                    onClick={() => submitRename(variant)}
                                  />
                                </Stack.Item>
                                <Stack.Item>
                                  <Button
                                    icon="times"
                                    onClick={() => setRenaming(null)}
                                  />
                                </Stack.Item>
                              </>
                            ) : (
                              <>
                                <Stack.Item>
                                  <Button
                                    icon="pencil"
                                    tooltip="Edit the pixels"
                                    onClick={() =>
                                      act('editCustomAccessory', {
                                        key: variant.key,
                                      })
                                    }
                                  />
                                </Stack.Item>
                                <Stack.Item>
                                  <Button
                                    icon="font"
                                    tooltip="Rename"
                                    onClick={() => startRename(variant)}
                                  />
                                </Stack.Item>
                                <Stack.Item>
                                  <Button
                                    icon="trash"
                                    color="bad"
                                    tooltip="Delete"
                                    onClick={() => setDeleting(variant)}
                                  />
                                </Stack.Item>
                              </>
                            )}
                          </Stack>
                        );
                      })}
                    </Section>
                  </Stack.Item>
                );
              })}
            </Stack>
          </Stack.Item>

          <Stack.Item>
            <CharacterPreview height="100%" id={data.character_preview_view} />
          </Stack.Item>
        </Stack>
      </Stack.Item>

    </Stack>
  );
};
