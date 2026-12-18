// THIS IS A METATSTRUCT (modular_zzmeta) UI FILE
import { useAtom } from 'jotai';
import { useEffect, useState } from 'react';
import { useBackend } from 'tgui/backend';
import {
  Box,
  Button,
  NoticeBox,
  NumberInput,
  Section,
  Stack,
} from 'tgui-core/components';
import { clamp } from 'tgui-core/math';
import { CharacterPreview } from '../common/CharacterPreview';
import { SpriteEditor } from '../common/SpriteEditor';
import {
  currentColorInternalAtom,
  dirAtom,
  layerAtom,
} from '../common/SpriteEditor/atoms';
import { hsv2rgb, isRgb } from '../common/SpriteEditor/colorSpaces';
import { Dir } from '../common/SpriteEditor/Types/types';
import type { CustomAccessoryEditorData } from './customAccessories';
import type { PreferencesMenuData } from './types';

const DIRS: { dir: Dir; label: string; icon: string }[] = [
  { dir: Dir.SOUTH, label: 'S', icon: 'arrow-down' },
  { dir: Dir.NORTH, label: 'N', icon: 'arrow-up' },
  { dir: Dir.EAST, label: 'E', icon: 'arrow-right' },
  { dir: Dir.WEST, label: 'W', icon: 'arrow-left' },
];

const CANVAS_PRESETS = [32, 48, 64];

/// BYOND draws an icon from its bottom-left corner, so a canvas larger than one tile keeps only
/// its bottom-left 32x32 on the character's tile and overflows up/right from there.
const TILE_SIZE = 32;

const MIN_ZOOM = 2;
const MAX_ZOOM = 24;
const DEFAULT_ZOOM = 14;

export const SpriteAccessoryEditor = (props: {
  editor: CustomAccessoryEditorData;
  previewId: string;
}) => {
  const { act, data } = useBackend<PreferencesMenuData>();
  const { editor, previewId } = props;
  const message = data.custom_accessory_message;
  const {
    sprite,
    undoStack,
    redoStack,
    toolFlags,
    name,
    tints,
    colorMode,
    greyscale,
    canToggleColorSpace,
    colourPreferenceKey,
    colourSlots,
    canChangeColourSlots,
    maxColourSlots,
    canvasMin,
    canvasMax,
    frame,
    frameCount,
    frameDelays,
    maxFrames,
    maxFrameDelay,
    loopCount,
    rewind,
  } = editor;

  const [selectedDir, setSelectedDir] = useAtom(dirAtom);
  // Canvas inputs are local until applied, so typing a size doesn't resize on every keystroke.
  const [canvasWidth, setCanvasWidth] = useState(editor.sprite.width);
  const [canvasHeight, setCanvasHeight] = useState(editor.sprite.height);
  const [pendingCount, setPendingCount] = useState<number | null>(null);
  // Shrinking the canvas crops pixels away, so it takes two clicks like reducing colours does.
  const [pendingResize, setPendingResize] = useState<{
    width: number;
    height: number;
  } | null>(null);

  useEffect(() => {
    setCanvasWidth(editor.sprite.width);
    setCanvasHeight(editor.sprite.height);
  }, [editor.sprite.width, editor.sprite.height]);
  const [selectedLayer, setSelectedLayer] = useAtom(layerAtom);
  const [showGrid, setShowGrid] = useState(true);
  // Clearing a frame is destructive, so the button asks twice.
  const [confirmClear, setConfirmClear] = useState(false);
  const [zoom, setZoom] = useState(DEFAULT_ZOOM);
  useEffect(() => {
    setConfirmClear(false);
  }, [frame]);

  // Greyscale parts only accept grey pixels. The paint colour survives a mode switch, so a
  // colour picked while editing a normal part would otherwise be silently rejected here.
  const [paintColor, setPaintColor] = useAtom(currentColorInternalAtom);
  useEffect(() => {
    if (!greyscale) {
      return;
    }
    const rgb = isRgb(paintColor) ? paintColor : hsv2rgb(paintColor);
    const luma = Math.round(0.299 * rgb.r + 0.587 * rgb.g + 0.114 * rgb.b);
    if (rgb.r === luma && rgb.g === luma && rgb.b === luma) {
      return;
    }
    setPaintColor({ r: luma, g: luma, b: luma });
  }, [greyscale]);

  // Changing the colour-slot count rebuilds the layer list, so a selection can point past the
  // end of it.
  useEffect(() => {
    if (selectedLayer >= sprite.layers.length) {
      setSelectedLayer(0);
    }
  }, [selectedLayer, sprite.layers.length]);

  // Keep the character preview turned to whatever direction is being painted. The atom persists
  // across editor sessions, so this also re-syncs on open rather than inheriting a stale angle.
  // A one-direction sprite can only ever show south, even if the atom was left at another angle
  // by a previous session.
  useEffect(() => {
    act('setCustomAccessoryPreviewDir', {
      dir: (sprite.dirs as number) < 4 ? Dir.SOUTH : selectedDir,
    });
  }, [selectedDir, sprite.dirs]);

  const { width, height, dirs, layers } = sprite;

  /// Growing the canvas is lossless; shrinking crops, so it asks first.
  const requestResize = (newWidth: number, newHeight: number) => {
    if (newWidth === width && newHeight === height) {
      return;
    }
    const shrinking = newWidth < width || newHeight < height;
    const alreadyPending =
      pendingResize?.width === newWidth && pendingResize?.height === newHeight;
    if (shrinking && !alreadyPending) {
      setPendingResize({ width: newWidth, height: newHeight });
      return;
    }
    setPendingResize(null);
    act('resizeCustomAccessoryCanvas', {
      width: newWidth,
      height: newHeight,
    });
  };

  return (
    <Stack fill vertical>
      <Stack.Item>
        <Section
          title={`Editing "${name}"`}
          buttons={
            <Stack>
              <Stack.Item>
                <Button
                  icon="check"
                  color="good"
                  onClick={() => act('applyCustomAccessoryEditor')}
                >
                  Apply
                </Button>
              </Stack.Item>
              <Stack.Item>
                <Button
                  icon="times"
                  color="bad"
                  onClick={() => act('closeCustomAccessoryEditor')}
                >
                  Cancel
                </Button>
              </Stack.Item>
            </Stack>
          }
        >
          <Stack align="center" justify="center" wrap>
            <Stack.Item>
              <SpriteEditor.Toolbar toolFlags={toolFlags} />
            </Stack.Item>
            <Stack.Item>
              <SpriteEditor.Undo stack={undoStack} />
            </Stack.Item>
            <Stack.Item>
              <SpriteEditor.Redo stack={redoStack} />
            </Stack.Item>
            <Stack.Item>
              <Button.Checkbox
                checked={showGrid}
                onClick={() => setShowGrid(!showGrid)}
              >
                Grid
              </Button.Checkbox>
            </Stack.Item>

            <Stack.Item>
              <Button
                icon="search-minus"
                disabled={zoom <= MIN_ZOOM}
                onClick={() => setZoom(clamp(zoom - 2, MIN_ZOOM, MAX_ZOOM))}
                tooltip="Zoom out"
              />
            </Stack.Item>
            <Stack.Item>
              <Button
                icon="search-plus"
                disabled={zoom >= MAX_ZOOM}
                onClick={() => setZoom(clamp(zoom + 2, MIN_ZOOM, MAX_ZOOM))}
                tooltip="Zoom in"
              />
            </Stack.Item>
            <Stack.Item color="label">{zoom}x</Stack.Item>
          </Stack>
        </Section>
      </Stack.Item>

      {!!message && (
        <Stack.Item>
          <NoticeBox info>
            <Stack align="center">
              <Stack.Item grow>{message}</Stack.Item>
              <Stack.Item>
                <Button
                  icon="times"
                  onClick={() => act('dismissCustomAccessoryMessage')}
                />
              </Stack.Item>
            </Stack>
          </NoticeBox>
        </Stack.Item>
      )}

      <Stack.Item grow>
        <Stack fill>
          <Stack.Item>
            <Stack vertical width="320px">
              {/* Canvas first: it is the frame everything else is painted into. */}
              <Stack.Item>
                <Section title="Canvas">
                <Stack>
                  {CANVAS_PRESETS.filter((size) => size <= canvasMax).map(
                    (size) => (
                      <Stack.Item key={size}>
                        <Button
                          fluid
                          selected={width === size && height === size}
                          tooltip={`${size}x${size}`}
                          color={
                            pendingResize?.width === size &&
                            pendingResize?.height === size
                              ? 'bad'
                              : undefined
                          }
                          onClick={() => requestResize(size, size)}
                        >
                          {size}
                        </Button>
                      </Stack.Item>
                    ),
                  )}
                </Stack>
                <Stack mt={0.5} align="center">
                  <Stack.Item>
                    <NumberInput
                      value={canvasWidth}
                      minValue={canvasMin}
                      maxValue={canvasMax}
                      width="4em"
                      onChange={(value) => setCanvasWidth(value)}
                    />
                  </Stack.Item>
                  <Stack.Item color="label">x</Stack.Item>
                  <Stack.Item>
                    <NumberInput
                      value={canvasHeight}
                      minValue={canvasMin}
                      maxValue={canvasMax}
                      width="4em"
                      onChange={(value) => setCanvasHeight(value)}
                    />
                  </Stack.Item>
                  <Stack.Item>
                    <Button
                      disabled={
                        canvasWidth === width &&
                        canvasHeight === height
                      }
                      tooltip="Pixels outside the new size are cropped"
                      color={
                        pendingResize?.width === canvasWidth &&
                        pendingResize?.height === canvasHeight
                          ? 'bad'
                          : undefined
                      }
                      onClick={() => requestResize(canvasWidth, canvasHeight)}
                    >
                      Resize
                    </Button>
                  </Stack.Item>
                </Stack>
              </Section>
              </Stack.Item>
              <Stack.Item>

                <Section
                  title="Colour"
                  buttons={
                    canToggleColorSpace ? (
                      <Button
                        icon={greyscale ? 'adjust' : 'palette'}
                        tooltip={
                          greyscale
                            ? 'This part is tinted by your character colours. Click to make it keep its own colours.'
                            : 'This part keeps its own colours. Click to make it greyscale and tintable.'
                        }
                        onClick={() =>
                          act('setCustomAccessoryColorSpace', {
                            greyscale: greyscale ? 0 : 1,
                          })
                        }
                      >
                        {greyscale ? 'Greyscale part' : 'Normal part'}
                      </Button>
                    ) : (
                      <Box color="label" italic>
                        {greyscale ? 'Always tinted' : 'Always own colours'}
                      </Box>
                    )
                  }
                >
                  <Box color="label" mb={1}>
                    {greyscale
                      ? 'Editing a greyscale part: paint in shades of grey, the game tints it with your colours.'
                      : 'Editing a normal part: it keeps the colours you paint.'}
                  </Box>

                  {/* How many of the part's colours the art uses, and the tints themselves.
                      Both live here because they are the same thing from the player's side. */}
                  {!!canChangeColourSlots && (
                    <>
                      <Box color="label" mb={0.5} fontSize="11px">
                        Colours used (tints 1..N of your palette, in order)
                      </Box>
                      <Stack mb={0.5}>
                        {Array.from(
                          { length: maxColourSlots },
                          (_, i) => i + 1,
                        ).map((count) => (
                          <Stack.Item key={count}>
                            <Button
                              fluid
                              selected={colourSlots === count}
                              color={pendingCount === count ? 'bad' : undefined}
                              tooltip={
                                count === colourSlots
                                  ? 'Already in use'
                                  : count < colourSlots
                                    ? 'Removes the colours above this one'
                                    : 'Adds a colour layer'
                              }
                              onClick={() => {
                                if (count === colourSlots) {
                                  return;
                                }
                                // Shrinking deletes art, so make the player click twice.
                                if (
                                  count < colourSlots &&
                                  pendingCount !== count
                                ) {
                                  setPendingCount(count);
                                  return;
                                }
                                setPendingCount(null);
                                act('setCustomAccessoryColorSlots', { count });
                              }}
                            >
                              {count}
                            </Button>
                          </Stack.Item>
                        ))}
                      </Stack>
                      {!!pendingCount && (
                        <NoticeBox danger mb={0.5} fontSize="11px">
                          Use {pendingCount} colour
                          {pendingCount === 1 ? '' : 's'}? The pixels of the
                          dropped colour{pendingCount === 1 ? '' : 's'} are
                          deleted. Click {pendingCount} again to confirm, or{' '}
                          <Button inline onClick={() => setPendingCount(null)}>
                            cancel
                          </Button>
                          .
                        </NoticeBox>
                      )}
                    </>
                  )}

                  {!!tints?.length && (
                    <>
                      <Box color="label" mb={0.5} fontSize="11px">
                        Click a tint to change it
                      </Box>
                      <Stack mb={1}>
                        {tints.map((tint) => (
                          <Stack.Item key={tint.index}>
                            <Button
                              width="1.6em"
                              height="1.6em"
                              disabled={!colourPreferenceKey}
                              tooltip={`Edit the ${tint.slot} colour`}
                              style={{
                                background: tint.colour,
                                border: '1px solid white',
                              }}
                              onClick={() =>
                                act('set_tricolor_preference', {
                                  preference: colourPreferenceKey,
                                  value: tint.index,
                                })
                              }
                            />
                          </Stack.Item>
                        ))}
                      </Stack>
                    </>
                  )}

                  <SpriteEditor.ColorPicker
                    colorMode={colorMode}
                    hslWidth="33%"
                  />
                </Section>
              </Stack.Item>
              <Stack.Item>
                <SpriteEditor.Palette />
              </Stack.Item>
            </Stack>
          </Stack.Item>

          {/* Canvas */}
          <Stack.Item
            grow
            textAlign="center"
            overflow="auto"
            maxHeight="70vh"
            p={1}
            onWheel={(ev) => {
              if (!ev.shiftKey) {
                return;
              }
              ev.preventDefault();
              setZoom(
                clamp(zoom - Math.sign(ev.deltaY) * 2, MIN_ZOOM, MAX_ZOOM),
              );
            }}
          >
            <Box inline p={1}>
              <Box inline style={{ position: 'relative', lineHeight: 0 }}>
                <SpriteEditor.Canvas
                  data={sprite}
                  showGrid={showGrid}
                  width={`${width * zoom}px`}
                  height={`${height * zoom}px`}
                />
                {/* The tile the character actually occupies. BYOND anchors an icon at its
                    bottom-left, so only this square lines up with the character and anything
                    outside it renders up/right of the tile - which is why an empty canvas
                    looked like nothing was happening. */}
                {(width > TILE_SIZE || height > TILE_SIZE) && (
                  <Box
                    style={{
                      position: 'absolute',
                      left: 0,
                      bottom: 0,
                      width: `${Math.min(TILE_SIZE, width) * zoom}px`,
                      height: `${Math.min(TILE_SIZE, height) * zoom}px`,
                      border: '1px dashed var(--color-good)',
                      boxSizing: 'border-box',
                      pointerEvents: 'none',
                    }}
                  />
                )}
              </Box>
            </Box>
          </Stack.Item>



          {/* Layers, directions, preview */}
          <Stack.Item>
            <Stack vertical width="280px">
              {/* 1. Live preview - the thing the player actually judges, so it goes first.
                  Direction buttons live inside it rather than in their own section. */}
              <Stack.Item>
                <Section
                  title="Live preview"
                  buttons={
                    <Button
                      icon="sync"
                      tooltip="Redraw the character preview from scratch"
                      onClick={() => act('refreshCustomAccessoryPreview')}
                    />
                  }
                >
                  <Stack justify="center">
                    <Stack.Item>
                      <CharacterPreview
                        height="160px"
                        width="160px"
                        id={previewId}
                      />
                    </Stack.Item>
                  </Stack>
                  <Stack mt={0.5} justify="center">
                    {DIRS.map(({ dir, label, icon }) => (
                      <Stack.Item key={label}>
                        <Button
                          icon={icon}
                          selected={selectedDir === dir}
                          disabled={(dirs as number) < 4 && dir !== Dir.SOUTH}
                          onClick={() => setSelectedDir(dir)}
                          tooltip={`Preview ${label}`}
                        />
                      </Stack.Item>
                    ))}
                  </Stack>
                  {/* Mirroring is a direction operation, so it lives with the direction buttons
                      rather than among the paint tools. */}
                  <Stack mt={0.5} justify="center">
                    <Stack.Item>
                      <Button
                        icon="arrows-alt"
                        disabled={
                          (dirs as number) < 4 ||
                          (selectedDir !== Dir.WEST && selectedDir !== Dir.EAST)
                        }
                        onClick={() => act('mirrorCustomAccessoryDirs', { dir: selectedDir })}
                        tooltip={
                          selectedDir === Dir.WEST
                            ? 'Copy the west view onto east, flipped'
                            : selectedDir === Dir.EAST
                              ? 'Copy the east view onto west, flipped'
                              : 'Select the west or east view to mirror it across'
                        }
                      >
                        Mirror W ↔ E
                      </Button>
                    </Stack.Item>
                  </Stack>
                </Section>
              </Stack.Item>

              {/* Layers */}
              <Stack.Item>
                <Section title="Layers">
                  <Box color="label" mb={0.5} fontSize="11px">
                    Click to select, checkbox to show/hide.
                  </Box>
                  {layers.map((layer, index) => (
                    <Stack key={index} align="center" mb={0.5}>
                      <Stack.Item>
                        <Button.Checkbox
                          checked={!!layer.visible}
                          onClick={() =>
                            act('spriteEditorCommand', {
                              command: 'toggleVisible',
                              layer: index + 1,
                            })
                          }
                        />
                      </Stack.Item>
                      <Stack.Item grow>
                        <Button
                          fluid
                          selected={selectedLayer === index}
                          onClick={() => setSelectedLayer(index)}
                          ellipsis
                        >
                          {layer.name}
                        </Button>
                      </Stack.Item>
                    </Stack>
                  ))}
                </Section>
              </Stack.Item>
            </Stack>
          </Stack.Item>
        </Stack>
      </Stack.Item>
      {/* META EDIT - ADDITION - START - CUSTOM_SPRITE_FRAMES */}
        {/* The animation strip sits under the canvas and centred, because it changes which frame
            you are painting rather than which tool you paint with - it belongs to the canvas, not
            the toolbar. */}
        <Stack.Item>
          <Stack align="center" justify="center" wrap>
            <Stack.Item>
              <Button
                icon="chevron-left"
                disabled={frame <= 1}
                tooltip="Previous frame"
                onClick={() =>
                  act('setCustomAccessoryFrame', { frame: frame - 1 })
                }
              />
            </Stack.Item>
            <Stack.Item color="label" width="4em" textAlign="center">
              {frame} / {frameCount}
            </Stack.Item>
            <Stack.Item>
              <Button
                icon="chevron-right"
                disabled={frame >= frameCount}
                tooltip="Next frame"
                onClick={() =>
                  act('setCustomAccessoryFrame', { frame: frame + 1 })
                }
              />
            </Stack.Item>
            <Stack.Item>
              <Button
                icon="plus"
                disabled={frameCount >= maxFrames}
                tooltip={`Duplicate this frame (max ${maxFrames})`}
                onClick={() => act('addCustomAccessoryFrame')}
              />
            </Stack.Item>
            <Stack.Item>
              <Button
                icon="minus"
                color="bad"
                disabled={frameCount <= 1}
                tooltip="Delete this frame"
                onClick={() => act('removeCustomAccessoryFrame')}
              />
            </Stack.Item>
            <Stack.Item ml={1}>
              <NumberInput
                value={frameDelays?.[frame - 1] ?? 1}
                minValue={1}
                maxValue={maxFrameDelay}
                width="4em"
                onChange={(value) =>
                  act('setCustomAccessoryFrameDelay', { delay: value })
                }
              />
            </Stack.Item>
            <Stack.Item color="label" fontSize="11px">
              hold
            </Stack.Item>
            <Stack.Item ml={1}>
              <NumberInput
                value={loopCount ?? 0}
                minValue={0}
                maxValue={100}
                width="4em"
                onChange={(value) =>
                  act('setCustomAccessoryLoop', { loop: value })
                }
              />
            </Stack.Item>
            <Stack.Item color="label" fontSize="11px">
              repeat
            </Stack.Item>
            <Stack.Item>
              <Button.Checkbox
                checked={!!rewind}
                tooltip="Ping-pong: play the frames forward, then back"
                onClick={() =>
                  act('setCustomAccessoryRewind', { rewind: rewind ? 0 : 1 })
                }
              >
                Ping-pong
              </Button.Checkbox>
            </Stack.Item>
            <Stack.Item ml={1}>
              <Button
                icon="broom"
                color={confirmClear ? 'bad' : undefined}
                tooltip={
                  confirmClear
                    ? 'Click again to wipe this frame'
                    : 'Wipe every pixel on this frame (other frames are untouched)'
                }
                onClick={() => {
                  if (!confirmClear) {
                    setConfirmClear(true);
                    return;
                  }
                  setConfirmClear(false);
                  act('clearCustomAccessoryFrame');
                }}
              >
                {confirmClear ? 'Clear frame?' : 'Clear'}
              </Button>
            </Stack.Item>
          </Stack>
        </Stack.Item>
        {/* META EDIT - ADDITION - END - CUSTOM_SPRITE_FRAMES */}
    </Stack>
  );
};
