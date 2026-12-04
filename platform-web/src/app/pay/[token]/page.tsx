import type { Metadata } from "next";
import { headers } from "next/headers";
import { allowLookup } from "@/lib/verifyDocument";
import { fetchPaymentLink, linkState, taka } from "@/lib/paymentLink";

type Props = { params: Promise<{ token: string }> };

// Public pages are not for search engines (spec §0.8).
export const metadata: Metadata = {
  title: "Pay online",
  robots: { index: false, follow: false },
};

// A payment link sent to the applicant opens this page (spec §3.18).
export default async function PayPage({ params }: Props) {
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
  const link = await fetchPaymentLink(token);
  if (!link) {
    return (
      <main>
        <h1>This payment link could not be found.</h1>
        <p lang="bn">এই পেমেন্ট লিংকটি পাওয়া যায়নি।</p>
      </main>
    );
  }
  const [en, bn] = linkState(link.status);
  return (
    <main>
      <p>{link.institution}</p>
      <h1>{link.head}</h1>
      <p
        style={{
          fontSize: 28,
          fontWeight: 700,
          fontVariantNumeric: "tabular-nums",
        }}
      >
        {taka(link.amount)}
      </p>
      {link.initial && <p>Name · নাম: {link.initial}.</p>}
      <p>
        {en} <span lang="bn">· {bn}</span>
      </p>
      {link.status === "open" && (
        <p>
          {link.gateway ?? "Online"}: paying here is not connected yet. Please
          pay at the office.{" "}
          <span lang="bn">
            এখানে পরিশোধ এখনও চালু হয়নি। অনুগ্রহ করে অফিসে পরিশোধ করুন।
          </span>
        </p>
      )}
    </main>
  );
}
