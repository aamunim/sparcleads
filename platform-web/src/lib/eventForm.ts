// The fair / event QR page (spec §6.5, decisions D203): /e/<code>. A visitor at the stall scans,
// types name and mobile (and up to three short fields) and the lead lands in the event.

import { bdMobile, rpcHeaders, rpcUrl, type FormCourse } from "./publicForm";

export type EventField = "course" | "area" | "education";

export type EventInfo = {
  open: boolean;
  event?: string;
  institution?: string;
  short_name?: string | null;
  fields?: EventField[];
  courses?: FormCourse[];
};

export type EventFields = {
  name: string;
  phone: string;
  course_id: string;
  area: string;
  education: string;
};

// Codes are 8 letters from an alphabet without I, L, O, 0 and 1; people may type lower case.
export const EVENT_CODE = /^[A-HJKMNP-Z2-9]{8}$/;

export function normaliseCode(raw: string): string | null {
  const c = raw.trim().toUpperCase();
  return EVENT_CODE.test(c) ? c : null;
}

export function eventTitle(info: EventInfo): string {
  const college = info.short_name || info.institution || "";
  return [info.event, college].filter(Boolean).join(" · ");
}

/** Name and mobile always; a course when the page offers courses and asks for one. */
export function validateEvent(
  f: EventFields,
  info: EventInfo,
): "name" | "phone" | "course" | null {
  if (f.name.trim().length === 0 || f.name.trim().length > 80) return "name";
  if (!bdMobile(f.phone)) return "phone";
  const courses = info.courses ?? [];
  if (
    (info.fields ?? []).includes("course") &&
    courses.length > 0 &&
    !courses.some((c) => c.id === f.course_id)
  ) {
    return "course";
  }
  return null;
}

/** Only the asked fields go out, with the mobile in 01XXXXXXXXX form. */
export function eventPayload(
  f: EventFields,
  info: EventInfo,
): Record<string, string> {
  const asked = info.fields ?? [];
  const out: Record<string, string> = {
    name: f.name.trim(),
    phone: bdMobile(f.phone) ?? "",
  };
  if (asked.includes("course") && f.course_id) out.course_id = f.course_id;
  if (asked.includes("area") && f.area.trim()) out.area = f.area.trim();
  if (asked.includes("education") && f.education) out.education = f.education;
  return out;
}

export async function fetchEventInfo(
  code: string,
  fetcher: typeof fetch = fetch,
): Promise<EventInfo | null> {
  const url = rpcUrl("public_event_info");
  if (!url || !process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY) return null;
  const c = normaliseCode(code);
  if (!c) return { open: false };
  try {
    const res = await fetcher(url, {
      method: "POST",
      headers: rpcHeaders(),
      body: JSON.stringify({ p_code: c }),
      cache: "no-store",
    });
    if (!res.ok) return null;
    return (await res.json()) as EventInfo;
  } catch {
    return null;
  }
}
