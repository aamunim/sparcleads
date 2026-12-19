import { afterEach, describe, expect, it, vi } from "vitest";
import {
  feedbackPayload,
  fetchFeedbackInfo,
  institutionName,
  question,
  sendError,
  type FeedbackInfo,
} from "./feedbackForm";

const info: FeedbackInfo = {
  state: "open",
  institution: "Sample College",
  institution_bn: "স্যাম্পল কলেজ",
  lang: "bn",
  question_en: "How was your visit to Sample College?",
  question_bn: "স্যাম্পল কলেজে আপনার ভিজিট কেমন ছিল?",
  ask_comment: true,
};
const token = "Ab12Cd34Ef56Gh78Ij90Kl";

describe("feedbackForm", () => {
  afterEach(() => vi.unstubAllEnvs());

  it("names the institution and asks in the chosen language", () => {
    expect(institutionName(info, "bn")).toBe("স্যাম্পল কলেজ");
    expect(institutionName(info, "en")).toBe("Sample College");
    expect(institutionName({ ...info, institution_bn: null }, "bn")).toBe("Sample College");
    expect(question(info, "en")).toBe("How was your visit to Sample College?");
    expect(question({ ...info, question_en: undefined }, "en")).toBe(info.question_bn);
  });

  it("sends a rating from 1 to 5 with a trimmed comment", () => {
    expect(feedbackPayload(token, 0, "", false, info)).toBeNull();
    expect(feedbackPayload(token, 6, "", false, info)).toBeNull();
    expect(feedbackPayload(token, 4, "  Nice campus ", true, info)).toEqual({
      p_token: token,
      p_rating: 4,
      p_comment: "Nice campus",
      p_contact_ok: true,
    });
    expect(feedbackPayload(token, 3, "x".repeat(600), false, info)?.p_comment).toHaveLength(500);
  });

  it("drops the comment when the page does not ask for one", () => {
    expect(feedbackPayload(token, 5, "hello", false, { ...info, ask_comment: false })?.p_comment).toBeNull();
    expect(feedbackPayload(token, 5, "   ", false, info)?.p_comment).toBeNull();
  });

  it("explains send errors in both languages", () => {
    expect(sendError("en", "busy")).toMatch(/few minutes/);
    expect(sendError("bn", "unknown")).toBe(sendError("bn", "invalid"));
  });

  it("does not call the server for a malformed token", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://db.example");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "anon");
    const fetcher = vi.fn();
    expect(await fetchFeedbackInfo("short", fetcher as unknown as typeof fetch)).toEqual({ state: "invalid" });
    expect(fetcher).not.toHaveBeenCalled();
  });

  it("loads the page state from the server", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://db.example");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "anon");
    const fetcher = vi.fn().mockResolvedValue({ ok: true, json: async () => info });
    expect(await fetchFeedbackInfo(token, fetcher as unknown as typeof fetch)).toEqual(info);
    expect(fetcher).toHaveBeenCalledWith(
      "https://db.example/rest/v1/rpc/public_feedback_info",
      expect.objectContaining({ method: "POST", body: JSON.stringify({ p_token: token }) }),
    );
  });
});
