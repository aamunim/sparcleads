import { afterEach, describe, expect, it, vi } from "vitest";
import {
  eventPayload,
  eventTitle,
  fetchEventInfo,
  normaliseCode,
  validateEvent,
  type EventFields,
  type EventInfo,
} from "./eventForm";

const info: EventInfo = {
  open: true,
  event: "Education Fair 2027",
  institution: "Sample College",
  fields: ["course", "area"],
  courses: [{ id: "c1", name: "BBA" }],
};
const blank: EventFields = {
  name: "Rahim",
  phone: "01300000123",
  course_id: "c1",
  area: "",
  education: "HSC",
};

describe("eventForm", () => {
  afterEach(() => vi.unstubAllEnvs());

  it("normalises codes", () => {
    expect(normaliseCode(" ab2cd3ef ")).toBe("AB2CD3EF");
    expect(normaliseCode("AB2CD3E0")).toBeNull();
    expect(normaliseCode("ABC")).toBeNull();
  });

  it("builds the title from the event and college", () => {
    expect(eventTitle(info)).toBe("Education Fair 2027 · Sample College");
    expect(eventTitle({ ...info, short_name: "SC" })).toBe(
      "Education Fair 2027 · SC",
    );
  });

  it("validates name, mobile and course", () => {
    expect(validateEvent(blank, info)).toBeNull();
    expect(validateEvent({ ...blank, name: " " }, info)).toBe("name");
    expect(validateEvent({ ...blank, phone: "12345" }, info)).toBe("phone");
    expect(validateEvent({ ...blank, course_id: "" }, info)).toBe("course");
    expect(
      validateEvent({ ...blank, course_id: "" }, { ...info, fields: ["area"] }),
    ).toBeNull();
  });

  it("sends only the asked fields", () => {
    expect(
      eventPayload(
        { ...blank, phone: "+8801300000123", area: " Mirpur " },
        info,
      ),
    ).toEqual({
      name: "Rahim",
      phone: "01300000123",
      course_id: "c1",
      area: "Mirpur",
    });
  });

  it("fetches info without caching and refuses bad codes locally", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://db.example");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "anon");
    const fetcher = vi.fn(
      async () => new Response(JSON.stringify(info)),
    ) as unknown as typeof fetch;
    expect(await fetchEventInfo("nope", fetcher)).toEqual({ open: false });
    expect(await fetchEventInfo("ab2cd3ef", fetcher)).toEqual(info);
    const call = (fetcher as unknown as ReturnType<typeof vi.fn>).mock.calls[0];
    expect(call[0]).toBe("https://db.example/rest/v1/rpc/public_event_info");
    expect(JSON.parse(call[1].body)).toEqual({ p_code: "AB2CD3EF" });
    expect(call[1].cache).toBe("no-store");
  });
});
