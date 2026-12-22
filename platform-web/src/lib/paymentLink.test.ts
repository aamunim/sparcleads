import { afterEach, describe, expect, it, vi } from "vitest";
import { backMessage, fetchPaymentLink, linkState, taka } from "./paymentLink";

const TOKEN = "c".repeat(43);

describe("pay page helpers", () => {
  afterEach(() => vi.unstubAllEnvs());

  it("shows taka with Indian grouping", () => {
    expect(taka(150000)).toBe("৳1,50,000");
    expect(taka(2000.5)).toBe("৳2,000.5");
  });

  it("explains each state in both languages", () => {
    expect(linkState("paid")[0]).toBe("Paid. Thank you.");
    expect(linkState("expired")[1]).toContain("মেয়াদ");
  });

  it("tells a payer who came back what happened, but never claims a payment the link does not show", () => {
    expect(backMessage("failed", "open")?.[0]).toContain("try again");
    expect(backMessage("check", "open")?.[1]).toContain("আবার দেবেন না");
    expect(backMessage("ok", "open")).toBeNull();
    expect(backMessage("failed", "paid")).toBeNull();
    expect(backMessage("nonsense", "open")).toBeNull();
    expect(backMessage(undefined, "open")).toBeNull();
  });

  it("asks Supabase only for a well-formed token", async () => {
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_URL", "https://x.supabase.co");
    vi.stubEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY", "anon");
    const fetcher = vi.fn<typeof fetch>(
      async () => new Response(JSON.stringify({ head: "Admission fee" })),
    );
    expect(await fetchPaymentLink("short", fetcher)).toBeNull();
    expect(fetcher).not.toHaveBeenCalled();
    expect((await fetchPaymentLink(TOKEN, fetcher))?.head).toBe(
      "Admission fee",
    );
    expect(fetcher.mock.calls[0][0]).toBe(
      "https://x.supabase.co/rest/v1/rpc/payment_link_public",
    );
  });
});
