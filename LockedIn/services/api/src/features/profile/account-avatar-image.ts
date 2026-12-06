import sharp from "sharp";

export const accountAvatarUploadLimit = 700 * 1024;

export async function normalizeAccountAvatar(bytes: Buffer) {
  if (!bytes.length || bytes.length > accountAvatarUploadLimit) throw Error("Invalid account photo");
  const image = sharp(bytes, { limitInputPixels: 2_000_000, failOn: "warning", animated: true }).timeout({ seconds: 5 });
  const meta = await image.metadata();
  if (meta.format !== "jpeg" || (meta.pages ?? 1) !== 1 || (meta.width ?? 0) < 80 || (meta.height ?? 0) < 80) {
    throw Error("Invalid account photo");
  }
  return image.rotate().resize(256, 256, { fit: "cover" }).toColourspace("srgb").jpeg({ quality: 82 }).toBuffer();
}
