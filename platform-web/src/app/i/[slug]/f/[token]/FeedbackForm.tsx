"use client";

import { useState } from "react";
import { rpcHeaders, rpcUrl } from "@/lib/publicForm";
import {
  COMMENT_MAX,
  feedbackPayload,
  question,
  sendError,
  TEXT,
  type FeedbackInfo,
  type Lang,
} from "@/lib/feedbackForm";

type Props = { token: string; info: FeedbackInfo };

const starButton = (on: boolean): React.CSSProperties => ({
  fontSize: 40,
  lineHeight: 1,
  padding: 4,
  background: "none",
  border: "none",
  cursor: "pointer",
  color: on ? "#e8a317" : "#c4c4c4",
});

export default function FeedbackForm({ token, info }: Props) {
  const [lang, setLang] = useState<Lang>(info.lang ?? "bn");
  const [rating, setRating] = useState(0);
  const [comment, setComment] = useState("");
  const [contactOk, setContactOk] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState<null | "thanks" | "already">(null);
  const t = TEXT[lang];

  async function send(e: React.FormEvent) {
    e.preventDefault();
    const body = feedbackPayload(token, rating, comment, contactOk, info);
    if (!body) return setError(t.pick);
    const url = rpcUrl("public_feedback_submit");
    if (!url) return setError(sendError(lang, "network"));
    setBusy(true);
    setError(null);
    try {
      const res = await fetch(url, { method: "POST", headers: rpcHeaders(), body: JSON.stringify(body) });
      const out = res.ok ? ((await res.json()) as { ok?: boolean; error?: string }) : null;
      if (!out) setError(sendError(lang, "network"));
      else if (out.ok === true) setDone("thanks");
      else if (out.error === "done") setDone("already");
      else if (out.error === "expired") setError(t.expired);
      else setError(sendError(lang, out.error));
    } catch {
      setError(sendError(lang, "network"));
    } finally {
      setBusy(false);
    }
  }

  const switcher = (
    <p style={{ textAlign: "right", margin: 0 }}>
      <button type="button" onClick={() => setLang(lang === "bn" ? "en" : "bn")} lang={lang === "bn" ? "en" : "bn"}>
        {t.other}
      </button>
    </p>
  );

  if (done) {
    return (
      <section lang={lang}>
        {switcher}
        <h1>{done === "thanks" ? t.thanks : t.done}</h1>
        {done === "thanks" && <p>{t.thanksBody}</p>}
      </section>
    );
  }

  return (
    <form onSubmit={send} lang={lang} style={{ display: "grid", gap: 16 }}>
      {switcher}
      <h1 style={{ fontSize: 22, margin: 0 }}>{question(info, lang)}</h1>
      {error && (
        <p role="alert" style={{ color: "#b42318", margin: 0 }}>
          {error}
        </p>
      )}
      <div role="radiogroup" aria-label={question(info, lang)} style={{ display: "flex", justifyContent: "center", gap: 4 }}>
        {[1, 2, 3, 4, 5].map((n) => (
          <button
            key={n}
            type="button"
            role="radio"
            aria-checked={rating === n}
            aria-label={`${n}/5 · ${t.stars[n - 1]}`}
            title={t.stars[n - 1]}
            onClick={() => setRating(n)}
            style={starButton(n <= rating)}
          >
            ★
          </button>
        ))}
      </div>
      {rating > 0 && <p style={{ textAlign: "center", margin: 0 }}>{t.stars[rating - 1]}</p>}
      {info.ask_comment !== false && (
        <label>
          {t.comment}
          <textarea
            value={comment}
            maxLength={COMMENT_MAX}
            rows={4}
            onChange={(e) => setComment(e.target.value)}
            style={{ display: "block", width: "100%", padding: 10, fontSize: 16, boxSizing: "border-box" }}
          />
        </label>
      )}
      <fieldset style={{ border: "none", padding: 0, margin: 0 }}>
        <legend>{t.contact}</legend>
        <label style={{ marginRight: 16 }}>
          <input type="radio" name="contact" checked={contactOk} onChange={() => setContactOk(true)} /> {t.yes}
        </label>
        <label>
          <input type="radio" name="contact" checked={!contactOk} onChange={() => setContactOk(false)} /> {t.no}
        </label>
      </fieldset>
      <button type="submit" disabled={busy} style={{ padding: 12, fontSize: 18 }}>
        {busy ? t.sending : t.send}
      </button>
    </form>
  );
}
