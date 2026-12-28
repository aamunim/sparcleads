import { afterEach, describe, expect, it, vi } from "vitest";
import {
  allowLookup,
  docTypeName,
  fetchVerified,
  issuedDate,
} from "./verifyDocument";

const TOKEN = "b".repeat(43);

describe("verify page helpers", () => {
  it("names the document types", () => {
    expect(docTypeName("receipt")).toEqual(["Money receipt", "মানি রসিদ"]);
    expect(docTypeName("other")[0]).toBe("Document");
  });

  it("formats the date in Dhaka time", () => {
    expect(issuedDate("2026-12-03T20:00:00Z")).toBe("4 Dec 2026");
  });

  it("allows 150 lookups a minute per address", () => {
    const now = 1_000_000;
    for (let i = 0; i < 150; i++)
      expect(allowLookup("1.2.3.4", now + i)).toBe(true);
    expect(allowLookup("1.2.3.4", now + 151)).toBe(false);
    expect(allowLookup("5.6.7.8", now + 151)).toBe(true);
    expect(allowLookup("1.2.3.4", now + 61_000)).toBe(true);
  });
});

describe("fetchVerified", () => {
  afterEach(() => vi.unstubAllEnvs());

  it("refuses a bad token without calling Supabase", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://x.supabase.co");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "anon");
    const f = vi.fn();
    expect(
      await fetchVerified("short", f as unknown as typeof fetch),
    ).toBeNull();
    expect(f).not.toHaveBeenCalled();
  });

  it("returns the document", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://x.supabase.co");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "anon");
    const doc = {
      institution: "Green School",
      doc_type: "receipt",
      number: "RCP-2026-00001",
      issued_at: "2026-12-04T05:00:00Z",
      status: "valid",
      initial: "R",
    };
    const f = vi.fn().mockResolvedValue({ ok: true, json: async () => doc });
    expect(await fetchVerified(TOKEN, f as unknown as typeof fetch)).toEqual(
      doc,
    );
    expect(f.mock.calls[0][0]).toBe(
      "https://x.supabase.co/rest/v1/rpc/verify_document",
    );
  });
});
