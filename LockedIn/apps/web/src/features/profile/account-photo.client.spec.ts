import { afterEach, expect, it, vi } from "vitest";
import { requestAccountPhoto } from "./account-photo.client";

afterEach(() => vi.unstubAllGlobals());

it("uploads a JPEG to the private account endpoint with the authenticated owner header", async () => {
  const jpeg = new Blob(["photo"], { type: "image/jpeg" });
  const fetchMock = vi.fn().mockResolvedValue(new Response(jpeg));
  vi.stubGlobal("fetch", fetchMock);
  expect((await requestAccountPhoto("owner", "PUT", jpeg))?.type).toBe("image/jpeg");
  expect(fetchMock).toHaveBeenCalledWith(expect.stringMatching(/\/api\/profile\/account-photo$/), expect.objectContaining({
    method: "PUT", body: jpeg, credentials: "include", cache: "no-store",
    headers: { "X-Profile-Owner": "owner", Accept: "image/jpeg", "Content-Type": "image/jpeg" },
  }));
});

it("uses the preset fallback when there is no photo or it was removed", async () => {
  vi.stubGlobal("fetch", vi.fn().mockImplementation(async () => new Response(null, { status: 204 })));
  await expect(requestAccountPhoto("owner")).resolves.toBeNull();
  await expect(requestAccountPhoto("owner", "DELETE")).resolves.toBeNull();
});

it("does not try to render an unexpected response as a photo", async () => {
  vi.stubGlobal("fetch", vi.fn().mockResolvedValue(new Response("<html>")));
  await expect(requestAccountPhoto("owner")).rejects.toThrow("unexpected response");
});
