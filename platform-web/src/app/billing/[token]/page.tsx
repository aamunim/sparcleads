import type { Metadata } from "next";
import { headers } from "next/headers";
import { allowLookup } from "@/lib/verifyDocument";
import { PrintButton } from "./PrintButton";
import { SlipForm } from "./SlipForm";
import { taka } from "@/lib/paymentLink";
import {
  dhakaDay,
  fetchBillingInvoice,
  gatewayNames,
} from "@/lib/billingInvoice";

type Props = {
  params: Promise<{ token: string }>;
  searchParams: Promise<{ pay?: string }>;
};

// Public pages are not for search engines (spec §0.8).
export const metadata: Metadata = {
  title: "Invoice",
  robots: { index: false, follow: false },
};

// After a gateway sends the payer back (billing-webhook adds ?pay=…).
// Gateways with an adapter in billing-pay; the rest show "coming soon".
const ONLINE = new Set(["bkash", "nagad", "sslcommerz"]);
const GATEWAY_LABEL: Record<string, string> = {
  bkash: "bKash",
  nagad: "Nagad",
  sslcommerz: "Card (SSLCommerz)",
};

const PAY_NOTES: Record<string, [string, string]> = {
  ok: ["✅ Payment received. Thank you.", "পেমেন্ট পাওয়া গেছে। ধন্যবাদ।"],
  failed: [
    "The payment did not go through. Nothing was charged.",
    "পেমেন্ট হয়নি। কোনো টাকা কাটা হয়নি।",
  ],
  check: [
    "We are checking this payment and will confirm it soon.",
    "পেমেন্টটি যাচাই হচ্ছে, শীঘ্রই নিশ্চিত করা হবে।",
  ],
};

// The owner opens this from the app to pay the subscription (spec §8.5, D215).
export default async function BillingPage({ params, searchParams }: Props) {
  const { token } = await params;
  const { pay } = await searchParams;
  const payNote = PAY_NOTES[pay ?? ""];
  const h = await headers();
  const ip = (h.get("x-forwarded-for") ?? "").split(",")[0].trim() || "unknown";
  if (!allowLookup(ip)) {
    return (
      <main>
        <h1>Too many tries</h1>
        <p>Please wait a minute and try again.</p>
        <p lang="bn">এক মিনিট পর আবার চেষ্টা করুন।</p>
      </main>
    );
  }
  const inv = await fetchBillingInvoice(token);
  if (!inv) {
    return (
      <main>
        <h1>This invoice could not be found.</h1>
        <p lang="bn">এই ইনভয়েসটি পাওয়া যায়নি। অ্যাপ থেকে আবার খুলুন।</p>
      </main>
    );
  }
  const gateways = gatewayNames(inv.gateways ?? []);
  const base = process.env.NEXT_PUBLIC_SUPABASE_URL?.replace(/\/+$/, "");
  const payUrl = base ? `${base}/functions/v1/billing-pay` : null;
  const cell = { padding: "6px 0", borderBottom: "1px solid #ddd" } as const;
  const money = {
    ...cell,
    textAlign: "right",
    fontVariantNumeric: "tabular-nums",
  } as const;
  return (
    <main>
      <p>{inv.seller?.name ?? ""}</p>
      <h1>Invoice {inv.number}</h1>
      {payNote && (
        <p role="status" className="no-print">
          {payNote[0]} <span lang="bn">· {payNote[1]}</span>
        </p>
      )}
      <p>
        {inv.buyer?.legal_name ?? inv.institution}
        {inv.buyer?.address ? ` · ${inv.buyer.address}` : ""}
        {inv.buyer?.bin ? ` · BIN ${inv.buyer.bin}` : ""}
      </p>
      <p>
        {inv.plan ?? ""} ·{" "}
        {inv.period === "yearly" ? "Yearly · বার্ষিক" : "Monthly · মাসিক"}
        {inv.period_start
          ? ` · ${dhakaDay(inv.period_start)} – ${dhakaDay(inv.period_end)}`
          : ""}
      </p>
      <table style={{ width: "100%", borderCollapse: "collapse" }}>
        <tbody>
          {inv.lines.map((l, i) => (
            <tr key={i}>
              <td style={cell}>{l.text}</td>
              <td style={money}>{taka(l.amount)}</td>
            </tr>
          ))}
          {inv.vat_amount > 0 && (
            <tr>
              <td style={cell}>VAT · ভ্যাট {inv.vat_rate}%</td>
              <td style={money}>{taka(inv.vat_amount)}</td>
            </tr>
          )}
          <tr>
            <td style={{ ...cell, fontWeight: 700 }}>Total · মোট</td>
            <td style={{ ...money, fontWeight: 700, fontSize: 22 }}>
              {taka(inv.total)}
            </td>
          </tr>
        </tbody>
      </table>
      {inv.status === "paid" ? (
        <p>
          Paid on {dhakaDay(inv.paid_at)}. Thank you.{" "}
          <span lang="bn">· পরিশোধ হয়েছে। ধন্যবাদ।</span>
        </p>
      ) : (
        <>
          {inv.due_at && (
            <p>
              Pay by {dhakaDay(inv.due_at)}{" "}
              <span lang="bn">· এর মধ্যে পরিশোধ করুন</span>
            </p>
          )}
          {inv.pending && (
            <p>
              A payment is being checked.{" "}
              <span lang="bn">· একটি পেমেন্ট যাচাই হচ্ছে।</span>
            </p>
          )}
          <h2>Pay online · অনলাইনে</h2>
          {gateways.length === 0 ? (
            <p>
              Online payment is not available yet. Please pay by bank transfer.{" "}
              <span lang="bn">
                অনলাইন পেমেন্ট এখনও চালু হয়নি। ব্যাংক ট্রান্সফারে পরিশোধ করুন।
              </span>
            </p>
          ) : (
            <div className="no-print">
              {gateways.map((g) =>
                payUrl && ONLINE.has(g.toLowerCase()) ? (
                  <form key={g} method="post" action={payUrl}>
                    <input type="hidden" name="token" value={token} />
                    <input
                      type="hidden"
                      name="gateway"
                      value={g.toLowerCase()}
                    />
                    <button type="submit">
                      Pay {taka(inv.total)} with{" "}
                      {GATEWAY_LABEL[g.toLowerCase()] ?? g}
                    </button>
                  </form>
                ) : (
                  <p key={g}>
                    {GATEWAY_LABEL[g.toLowerCase()] ?? g}: coming soon · শীঘ্রই
                  </p>
                ),
              )}
            </div>
          )}
          {inv.bank && (
            <>
              <h2>Bank transfer · ব্যাংক ট্রান্সফার</h2>
              <p style={{ whiteSpace: "pre-line" }}>{inv.bank}</p>
              <p>
                Write <b>{inv.number}</b> as the reference. We mark the invoice
                paid when the money arrives.{" "}
                <span lang="bn">
                  রেফারেন্সে {inv.number} লিখুন। টাকা পেলে আমরা ইনভয়েস পরিশোধিত
                  করব।
                </span>
              </p>
              <SlipForm token={token} sent={inv.slips ?? 0} />
            </>
          )}
        </>
      )}
      {inv.vat_text && <p className="muted">{inv.vat_text}</p>}
      <PrintButton />
    </main>
  );
}
