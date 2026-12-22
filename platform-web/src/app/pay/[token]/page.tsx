import type { Metadata } from "next";
import { headers } from "next/headers";
import { feeHead } from "@/lib/selfService";
import { allowLookup } from "@/lib/verifyDocument";
import { backMessage, fetchPaymentLink, linkState, taka } from "@/lib/paymentLink";

type Props = {
  params: Promise<{ token: string }>;
  searchParams: Promise<{ pay?: string | string[] }>;
};

// Public pages are not for search engines (spec §0.8).
export const metadata: Metadata = {
  title: "Pay online",
  robots: { index: false, follow: false },
};

// A payment link sent to the applicant opens this page (spec §3.18).
export default async function PayPage({ params, searchParams }: Props) {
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
  const { pay } = await searchParams;
  const said = backMessage(typeof pay === "string" ? pay : undefined, link.status);
  const base = process.env.NEXT_PUBLIC_SUPABASE_URL?.replace(/\/+$/, "");
  return (
    <main>
      <p>{link.institution}</p>
      <h1>
        {feeHead(link.head) !== link.head && <span lang="bn">{feeHead(link.head)} · </span>}
        {link.head}
      </h1>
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
      {said && (
        <p role="status">
          <strong lang="bn">{said[1]}</strong> <span>{said[0]}</span>
        </p>
      )}
      {link.status === "open" && link.test && link.gateway_ready && (
        <p>
          <strong lang="bn">পরীক্ষামূলক: আসল টাকা কাটা হবে না।</strong> Test mode: no real money is taken.
        </p>
      )}
      {link.status === "open" &&
        (link.gateway_ready && base ? (
          <form method="post" action={`${base}/functions/v1/fee-pay`}>
            <input type="hidden" name="token" value={token} />
            <button type="submit">
              <span lang="bn">{link.gateway ?? "অনলাইন"} দিয়ে পরিশোধ করুন</span> · Pay {taka(link.amount)}
            </button>
          </form>
        ) : (
          <p>
            Paying here is not connected yet. Please pay at the office.{" "}
            <span lang="bn">
              এখানে পরিশোধ এখনও চালু হয়নি। অনুগ্রহ করে অফিসে পরিশোধ করুন।
            </span>
          </p>
        ))}
    </main>
  );
}
