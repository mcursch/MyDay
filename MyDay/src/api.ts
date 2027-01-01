// The session lives in an HttpOnly cookie; this header proves the request came from MyDay's own pages.
export const headers = { "X-MyDay": "1" };
export const SIGNED_OUT = "myday-signed-out";

export async function send(path: string, method = "GET", body?: object) {
  const response = await fetch(path, { method, headers: body ? { ...headers, "Content-Type": "application/json" } : headers, body: body && JSON.stringify(body) });
  if (response.status === 401) window.dispatchEvent(new Event(SIGNED_OUT));
  return response;
}

/** Sends a request and returns an error message, or null when it worked. */
export async function attempt(path: string, body: object): Promise<string | null> {
  try {
    const response = await send(path, "POST", body);
    if (response.ok) return null;
    const detail = (await response.json().catch(() => null))?.detail;
    return typeof detail === "string" ? detail : "Check the details and try again";
  } catch {
    return "Could not reach MyDay";
  }
}
