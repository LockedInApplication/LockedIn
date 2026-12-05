export const API_URL = process.env.NEXT_PUBLIC_API_URL || "";

export class JourneyApiError extends Error {
  status: number;

  constructor(message: string, status: number, readonly code?: string) {
    super(message);
    this.status = status;
  }
}

export async function journeyRequest<T>(path: string, init?: RequestInit): Promise<T> {
  const headers = new Headers(init?.headers);
  if (init?.body !== undefined && !(init.body instanceof FormData) && !headers.has("Content-Type")) {
    headers.set("Content-Type", "application/json");
  }

  const response = await fetch(`${API_URL}${path}`, {
    ...init,
    credentials: "include",
    headers,
  });

  const data = (await response.json().catch(() => null)) as { error?: string; code?: string } | T | null;

  if (!response.ok) {
    const message =
      data && typeof data === "object" && "error" in data && typeof data.error === "string"
        ? data.error
        : "Something went wrong.";
    const code = data && typeof data === "object" && "code" in data && typeof data.code === "string" ? data.code : undefined;
    throw new JourneyApiError(message, response.status, code);
  }

  return data as T;
}
