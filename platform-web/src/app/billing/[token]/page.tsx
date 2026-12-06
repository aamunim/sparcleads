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

type Props = { params: Promise<{ token: string }> };

// Public pages are not for search engines (spec §0.8).
export const metadata: Metadata = {
  title: "Invoice",
  robots: { index: false, follow: false },
};

// The owner opens this from the app to pay the subscription (spec §8.5, D215).
export default async function BillingPage({ params }: Props) {
  const { token } = await params;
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
            <ul>
              {gateways.map((g) => (
                <li key={g}>{g}: coming soon · শীঘ্রই</li>
              ))}
            </ul>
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
