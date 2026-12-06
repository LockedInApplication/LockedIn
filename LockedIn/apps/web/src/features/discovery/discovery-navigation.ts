export function safeDiscoveryDestination(path:string):string|null{
  if(!path.startsWith("/") || path.startsWith("//") || path.includes("\\"))return null;
  const url=new URL(path,"https://lockedin.invalid");
  if(url.origin==="https://lockedin.invalid"&&url.pathname==="/verify-email"&&url.search==="?pending=1"&&!url.hash)return "/verify-email?pending=1";
  if(url.origin!=="https://lockedin.invalid" || !(/^\/(journey|profile|discover(?:\/(?:profile|matching))?|connections(?:\/[A-Za-z0-9-]+)?|messages\/[A-Za-z0-9-]+|your-space|discovery\/moderation)$/.test(url.pathname)))return null;
  return `${url.pathname}${url.search}${url.hash}`;
}

export type InboxThread = { kind: "shared" | "discovery"; id: string };

const isThreadId = (id: string | null): id is string => !!id && /^[A-Za-z0-9-]{1,80}$/.test(id);

export function selectedInboxThread(query: Pick<URLSearchParams, "get">): InboxThread | undefined {
  const shared = query.get("chat"), discovery = query.get("connection");
  if (shared !== null && discovery !== null) return undefined;
  if (isThreadId(shared)) return { kind: "shared", id: shared };
  if (isThreadId(discovery)) return { kind: "discovery", id: discovery };
}

export function inboxThreadDestination(href: string): string {
  const match = /^\/(messages|connections)\/([A-Za-z0-9-]{1,80})$/.exec(href);
  return match ? `/connections?${match[1] === "messages" ? "chat" : "connection"}=${match[2]}` : href;
}
