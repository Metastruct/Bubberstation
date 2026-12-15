import { sendAct as act } from 'tgui/events/act';
import { colorToHexString } from '../../colorSpaces';
import { bresenhamLine, constrainToIconGrid, copyLayer } from '../../helpers';
import { Tool } from '../Tool';
import type { LayerTransaction } from '../Transaction';
import type {
  Dir,
  SpriteData,
  SpriteEditorToolCancelContext,
  SpriteEditorToolContext,
  StringLayer,
} from '../types';

class PencilTransaction implements LayerTransaction {
  color: string;
  layer: number;
  dir: Dir;
  points: Map<string, [number, number]> = new Map();
  // META EDIT - ADDITION - START - CUSTOM_ACCESSORY_ACCESSORIES
  /// Right-click erases, so the stroke is committed as an eraser transaction.
  erasing: boolean;
  // META EDIT - ADDITION - END - CUSTOM_ACCESSORY_ACCESSORIES

  constructor(dir: Dir, layer: number, color: string, erasing = false) {
    this.dir = dir;
    this.layer = layer;
    this.color = color;
    // META EDIT - ADDITION - START - CUSTOM_ACCESSORY_ACCESSORIES
    this.erasing = erasing;
    // META EDIT - ADDITION - END - CUSTOM_ACCESSORY_ACCESSORIES
  }

  addPoint(x: number, y: number) {
    const hashKey = `${x},${y}`;
    if (this.points.has(hashKey)) return;
    this.points.set(`${x},${y}`, [x, y]);
  }

  getPreviewLayer(layer: StringLayer) {
    const outLayer = copyLayer(layer);
    // META EDIT - CHANGE - START - CUSTOM_ACCESSORY_ACCESSORIES
    // ORIGINAL: outLayer[y][x] = this.color;
    const previewColor = this.erasing ? '#00000000' : this.color;
    this.points.values().forEach(([x, y]) => {
      outLayer[y][x] = previewColor;
    });
    // META EDIT - CHANGE - END - CUSTOM_ACCESSORY_ACCESSORIES
    return outLayer;
  }

  commit() {
    // META EDIT - CHANGE - START - CUSTOM_ACCESSORY_ACCESSORIES
    // ORIGINAL: always emitted a "pencil" transaction.
    // Erasing goes through the eraser transaction so the server clears the pixels outright
    // rather than blending a transparent colour over them.
    act('spriteEditorCommand', {
      command: 'transaction',
      transaction: this.erasing
        ? {
            type: 'eraser',
            name: 'Eraser',
            layer: this.layer + 1,
            dir: `${this.dir}`,
            points: this.points.values().toArray(),
          }
        : {
            type: 'pencil',
            name: 'Pencil',
            layer: this.layer + 1,
            dir: `${this.dir}`,
            color: this.color,
            points: this.points.values().toArray(),
          },
    });
    // META EDIT - CHANGE - END - CUSTOM_ACCESSORY_ACCESSORIES
  }
}

export class Pencil extends Tool {
  icon = 'pencil';
  name = 'Pencil';
  currentTransaction: PencilTransaction | null;
  lastPoint: [number, number] | null = null;

  onMouseDown(
    context: SpriteEditorToolContext,
    data: SpriteData,
    x: number,
    y: number,
    isRightClick: boolean,
  ) {
    const {
      selectedDir,
      selectedLayer,
      currentColor,
      setPreviewLayer,
      setPreviewData,
    } = context;
    const { width, height, layers } = data;
    const [px, py, inBounds] = constrainToIconGrid(x, y, width, height);
    // META EDIT - CHANGE - START - CUSTOM_ACCESSORY_ACCESSORIES
    // ORIGINAL: if (isRightClick) return;
    // Right-click with the pencil erases, which is what a pixel editor should do.
    this.currentTransaction = new PencilTransaction(
      selectedDir,
      selectedLayer,
      colorToHexString(currentColor),
      !!isRightClick,
    );
    // META EDIT - CHANGE - END - CUSTOM_ACCESSORY_ACCESSORIES
    if (inBounds) {
      this.currentTransaction.addPoint(px, py);
    }
    this.lastPoint = [px, py];
    setPreviewLayer(selectedLayer);
    setPreviewData(
      this.currentTransaction.getPreviewLayer(
        layers[selectedLayer].data[selectedDir]!,
      ),
    );
    return true;
  }

  onMouseMove(
    context: SpriteEditorToolContext,
    data: SpriteData,
    x: number,
    y: number,
  ) {
    const { currentTransaction, lastPoint } = this;
    if (!currentTransaction) return;
    const { setPreviewData } = context;
    const { width, height, layers } = data;
    const { dir, layer } = currentTransaction;
    const [px, py] = constrainToIconGrid(x, y, width, height);
    const [opx, opy] = lastPoint!;
    bresenhamLine(opx, opy, px, py, (x, y) => {
      if (x < 0 || x >= width || y < 0 || y >= height) {
        return;
      }
      currentTransaction.addPoint(x, y);
    });
    this.lastPoint = [px, py];
    setPreviewData(
      currentTransaction.getPreviewLayer(layers[layer].data[dir]!),
    );
  }

  onMouseUp(
    context: SpriteEditorToolContext,
    data: SpriteData,
    x: number,
    y: number,
  ) {
    if (!this.currentTransaction) return;
    if (this.currentTransaction.points.size !== 0) {
      this.currentTransaction.commit();
    }
    this.currentTransaction = null;
    this.lastPoint = null;
  }

  cancel(context: SpriteEditorToolCancelContext) {
    this.currentTransaction = null;
    const { setPreviewLayer, setPreviewData } = context;
    setPreviewLayer(undefined);
    setPreviewData(undefined);
    this.lastPoint = null;
  }
}
