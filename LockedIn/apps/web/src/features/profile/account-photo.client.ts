import { API_URL, JourneyApiError } from "@/features/journey/journey.client";

export async function requestAccountPhoto(userId: string, method = "GET", body?: Blob, signal?: AbortSignal) {
  const headers: Record<string, string> = { "X-Profile-Owner": userId, Accept: "image/jpeg" };
  if (body) headers["Content-Type"] = "image/jpeg";
  const response = await fetch(`${API_URL}/api/profile/account-photo`, {
    method, body, signal, headers, credentials: "include", cache: "no-store",
  });
  if (!response.ok) {
    const data = await response.json().catch(() => null);
    throw new JourneyApiError(typeof data?.error === "string" ? data.error : "Could not access your account photo.", response.status);
  }
  if (response.status === 204) return null;
  if (response.headers.get("Content-Type")?.split(";")[0] !== "image/jpeg") {
    throw new Error("The account photo service returned an unexpected response.");
  }
  return response.blob();
}

export async function prepareAccountPhoto(file: File): Promise<Blob> {
  if (!/^image\/(jpeg|png|webp)$/.test(file.type) || file.size > 10 * 1024 * 1024) {
    throw new Error("Choose a JPEG, PNG, or WebP photo up to 10 MB.");
  }
  const image = await createImageBitmap(file).catch(() => { throw new Error("This photo could not be opened."); });
  try {
    const side = Math.min(image.width, image.height);
    if (side < 80) throw new Error("Choose a photo at least 80 pixels wide and tall.");
    const canvas = document.createElement("canvas");
    canvas.width = canvas.height = 256;
    const context = canvas.getContext("2d");
    if (!context) throw new Error("This browser could not prepare the photo.");
    context.fillStyle = "white";
    context.fillRect(0, 0, 256, 256);
    context.drawImage(image, (image.width - side) / 2, (image.height - side) / 2, side, side, 0, 0, 256, 256);
    return await new Promise<Blob>((resolve, reject) => canvas.toBlob(
      blob => blob?.type === "image/jpeg" ? resolve(blob) : reject(new Error("This browser could not prepare the photo.")),
      "image/jpeg", 0.9,
    ));
  } finally {
    image.close();
  }
}
