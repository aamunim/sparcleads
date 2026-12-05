import { afterEach, describe, expect, it, vi } from "vitest";
import { dhakaDay, fetchBillingInvoice, gatewayNames } from "./billingInvoice";

const TOKEN = "b".repeat(43);

describe("billing page helpers", () => {
  afterEach(() => vi.unstubAllEnvs());

  it("keeps only plain gateway names", () => {
    expect(
      gatewayNames(["bKash", { name: "Nagad" }, { x: 1 }, "<script>", 5]),
    ).toEqual(["bKash", "Nagad"]);
  });

  it("shows the day in Dhaka", () => {
    expect(dhakaDay("2026-12-05T20:00:00Z")).toBe("6 Dec 2026");
    expect(dhakaDay(null)).toBe("");
  });

  it("asks Supabase only for a well-formed token", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://x.supabase.co");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "anon");
    const fetcher = vi.fn<typeof fetch>(
      async () => new Response(JSON.stringify({ number: "INV-2026-00001" })),
    );
    expect(await fetchBillingInvoice("short", fetcher)).toBeNull();
    expect(fetcher).not.toHaveBeenCalled();
    expect((await fetchBillingInvoice(TOKEN, fetcher))?.number).toBe(
      "INV-2026-00001",
    );
    expect(fetcher.mock.calls[0][0]).toBe(
      "https://x.supabase.co/rest/v1/rpc/billing_page",
    );
  });
});
