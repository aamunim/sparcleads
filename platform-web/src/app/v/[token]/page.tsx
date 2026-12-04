import type { Metadata } from "next";
import { headers } from "next/headers";
import {
  allowLookup,
  docTypeName,
  fetchVerified,
  issuedDate,
} from "@/lib/verifyDocument";

type Props = { params: Promise<{ token: string }> };

// Public pages are not for search engines (spec §0.8).
export const metadata: Metadata = {
  title: "Verify document",
  robots: { index: false, follow: false },
};

// The QR on a printed receipt or letter opens this page (spec §3.16).
export default async function VerifyDocumentPage({ params }: Props) {
  const { token } = await params;
  const h = await headers();
  const ip = (h.get("x-forwarded-for") ?? "").split(",")[0].trim() || "unknown";
  if (!allowLookup(ip)) {
    return (
      <main>
        <h1>Too many checks</h1>
        <p>Please wait a minute and try again.</p>
        <p lang="bn">এক মিনিট পর আবার চেষ্টা করুন।</p>
      </main>
    );
  }
  const doc = await fetchVerified(token);
  if (!doc) {
    return (
      <main>
        <h1>This document could not be verified.</h1>
        <p lang="bn">এই নথিটি যাচাই করা যায়নি।</p>
      </main>
    );
  }
  const [en, bn] = docTypeName(doc.doc_type);
  const valid = doc.status === "valid";
  return (
    <main>
      <p>{doc.institution}</p>
      <h1>
        {en} <span lang="bn">· {bn}</span>
      </h1>
      <p
        style={{
          fontSize: 24,
          fontWeight: 700,
          color: valid ? "#15803d" : "#b91c1c",
        }}
      >
        {valid ? "✓ Valid" : "✕ Void"}{" "}
        <span lang="bn">· {valid ? "বৈধ" : "বাতিল"}</span>
      </p>
      <dl>
        <dt>Number · নম্বর</dt>
        <dd style={{ fontVariantNumeric: "tabular-nums" }}>{doc.number}</dd>
        <dt>Date · তারিখ</dt>
        <dd>{issuedDate(doc.issued_at)}</dd>
        {doc.initial && (
          <>
            <dt>Name · নাম</dt>
            <dd>{doc.initial}.</dd>
          </>
        )}
      </dl>
    </main>
  );
}
