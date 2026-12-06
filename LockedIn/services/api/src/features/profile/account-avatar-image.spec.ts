import sharp from "sharp";
import { describe, expect, it } from "vitest";
import { normalizeAccountAvatar } from "./account-avatar-image.js";

describe("account avatar normalization", () => {
  it("stores a square JPEG without original EXIF metadata", async () => {
    const input = await sharp({
      create: { width: 650, height: 450, channels: 3, background: "purple" },
    }).jpeg().withExif({ IFD0: { Artist: "Private author" } }).toBuffer();
    expect((await sharp(input).metadata()).exif).toBeDefined();
    const avatar = await normalizeAccountAvatar(input);
    expect(await sharp(avatar).metadata()).toMatchObject({ format: "jpeg", width: 256, height: 256 });
    expect((await sharp(avatar).metadata()).exif).toBeUndefined();
  });

  it("rejects a non-JPEG even if it decodes as an image", async () => {
    const input = await sharp({
      create: { width: 120, height: 120, channels: 3, background: "white" },
    }).png().toBuffer();
    await expect(normalizeAccountAvatar(input)).rejects.toThrow();
  });
});
