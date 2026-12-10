# Little Pal Den Workshop prototype

Open `pookie-decorate-together.html` in a browser. Under **Room painter**, try different wall, bed-frame, and quilt colors. Under **Den Workshop**, choose an item, drag it (or use tap-to-place or the arrow controls), and try a new finish. Use **Simulate approval** to see when a proposal becomes the shared arrangement and, for a paid furnishing, when demo tokens are deducted.

This is a self-contained web prototype. No accounts, real purchases, synchronization, backend changes, or production deployment are included.

## Run locally

From this directory:

```sh
node --test den-editor.test.mjs
node build-den-editor.mjs
```

- `den-editor-state.mjs` contains the furnishing catalog and rules for placement, finishes, undo, and proposals.
- `den-editor-view.mjs` handles interaction and rendering. Add new items to the catalog with their artwork crop, dimensions, placement bounds, and finish mask.
- `pookie-place-the-lamp.html` is the earlier lamp-only prototype and the visual template for the build.
- `pookie-decorate-together.html` is the generated, portable preview. Rebuild it after source changes.
