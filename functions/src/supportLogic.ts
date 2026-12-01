export type NormalizedPriority = "low" | "normal" | "high" | "critical";

export const SLA_FIRST_RESPONSE_MS: Record<NormalizedPriority, number> = {
  critical: 15 * 60 * 1000, // 15 minutes
  high: 60 * 60 * 1000, // 1 hour
  normal: 4 * 60 * 60 * 1000, // 4 hours
  low: 12 * 60 * 60 * 1000, // 12 hours
};

export const SLA_RESOLUTION_MS: Record<NormalizedPriority, number> = {
  critical: 2 * 60 * 60 * 1000, // 2 hours
  high: 6 * 60 * 60 * 1000, // 6 hours
  normal: 24 * 60 * 60 * 1000, // 24 hours
  low: 48 * 60 * 60 * 1000, // 48 hours
};

/**
 * Normalizes incoming ticket priority strings (including legacy 'medium'/'urgent')
 * to the canonical 4-level priority scale: low | normal | high | critical.
 */
export function normalizeTicketPriority(raw: unknown): NormalizedPriority {
  const v = String(raw ?? "normal").trim().toLowerCase();
  if (v === "low") return "low";
  if (v === "high") return "high";
  if (v === "critical" || v === "urgent") return "critical";
  if (v === "normal" || v === "medium" || v === "") return "normal";
  throw new Error(`INVALID_PRIORITY:${v}`);
}

/**
 * Computes ISO SLA deadlines (first-response and resolution) relative to ticket creation time.
 */
export function computeSlaDeadlines(
  createdAtMs: number,
  priority: NormalizedPriority
): { firstResponseDueAt: string; resolutionDueAt: string } {
  const baseMs = Number.isFinite(createdAtMs) ? createdAtMs : Date.now();
  return {
    firstResponseDueAt: new Date(
      baseMs + SLA_FIRST_RESPONSE_MS[priority]
    ).toISOString(),
    resolutionDueAt: new Date(
      baseMs + SLA_RESOLUTION_MS[priority]
    ).toISOString(),
  };
}

/**
 * Computes elapsed duration in non-negative milliseconds between two ISO timestamps.
 */
export function computeElapsedMs(
  startIso: string | undefined | null,
  endIso: string
): number {
  const startMs = startIso ? Date.parse(startIso) : NaN;
  const endMs = Date.parse(endIso);
  if (!Number.isFinite(startMs) || !Number.isFinite(endMs)) return 0;
  return Math.max(0, endMs - startMs);
}

const ATTACHMENT_PATH_RE =
  /^support_attachments\/([a-zA-Z0-9_-]+)\/[a-zA-Z0-9._-]+$/;

/**
 * Validates optional Storage attachment URL/path so users cannot inject external scripts
 * or reference another user's private Storage namespace.
 */
export function validateSupportAttachment(
  attachmentUrl: unknown,
  attachmentPath: unknown,
  ticketOwnerUid: string
): { url: string | null; path: string | null } {
  const url = String(attachmentUrl ?? "").trim();
  const path = String(attachmentPath ?? "").trim();
  if (!url && !path) {
    return { url: null, path: null };
  }
  if (!url || !path) {
    throw new Error("ATTACHMENT_URL_AND_PATH_REQUIRED");
  }
  const match = ATTACHMENT_PATH_RE.exec(path);
  if (!match) {
    throw new Error("INVALID_ATTACHMENT_PATH");
  }
  if (match[1] !== ticketOwnerUid) {
    throw new Error("FORBIDDEN_ATTACHMENT_OWNER");
  }
  const allowedUrlPrefix =
    url.startsWith("https://") ||
    url.startsWith("http://127.0.0.1:") ||
    url.startsWith("http://10.0.2.2:") ||
    url.startsWith("http://localhost:");
  if (!allowedUrlPrefix || url.length > 2048) {
    throw new Error("INVALID_ATTACHMENT_URL");
  }
  return { url, path };
}

/**
 * Sanitizes client idempotency key (`client_request_id`) to safe RTDB key chars.
 */
export function sanitizeClientRequestId(raw: unknown): string | null {
  const trimmed = String(raw ?? "").trim();
  if (!trimmed) return null;
  if (!/^[a-zA-Z0-9_-]{8,80}$/.test(trimmed)) {
    throw new Error("INVALID_CLIENT_REQUEST_ID");
  }
  return trimmed;
}
