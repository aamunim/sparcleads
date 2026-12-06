"use client";

import { useState } from "react";
import { browserSupabase } from "@/lib/supabase/browser";
import { slipPath } from "@/lib/billingInvoice";

// Upload the bank deposit slip (§8.5.4): the file goes to the private billing-slips bucket in this invoice's folder,
// then the invoice records it for billing staff to check.
export function SlipForm({ token, sent }: { token: string; sent: number }) {
  const [state, setState] = useState<"idle" | "busy" | "done" | "error">(
    sent > 0 ? "done" : "idle",
  );
  const [error, setError] = useState("");
  async function send(form: FormData) {
    const file = form.get("slip");
    if (!(file instanceof File)) return;
    const path = slipPath(token, file.type, file.size);
    if (!path) {
      setState("error");
      setError("Use a photo or PDF up to 5 MB. · ৫ MB পর্যন্ত ছবি বা PDF দিন।");
      return;
    }
    const supabase = browserSupabase();
    if (!supabase) return;
    setState("busy");
    const up = await supabase.storage
      .from("billing-slips")
      .upload(path, file, { contentType: file.type });
    const rec = up.error
      ? up
      : await supabase.rpc("billing_slip_add", {
          p_token: token,
          p_path: path,
          p_note: String(form.get("note") ?? ""),
        });
    if (rec.error) {
      setState("error");
      setError(
        "The slip could not be sent. Try again. · স্লিপ পাঠানো যায়নি। আবার চেষ্টা করুন।",
      );
    } else {
      setState("done");
    }
  }
  return (
    <form action={send} className="no-print">
      {state === "done" && (
        <p role="status">
          Slip sent. Waiting for confirmation.{" "}
          <span lang="bn">· স্লিপ পাঠানো হয়েছে। নিশ্চিত করার অপেক্ষায়।</span>
        </p>
      )}
      <label>
        Deposit slip (photo or PDF) · জমার স্লিপ
        <input
          type="file"
          name="slip"
          accept="image/png,image/jpeg,image/webp,application/pdf"
          required
        />
      </label>
      <label>
        Note (optional) · নোট
        <input name="note" maxLength={300} />
      </label>
      <button type="submit" disabled={state === "busy"}>
        {state === "done" ? "Send another slip" : "Send slip"} · পাঠান
      </button>
      {state === "error" && <p role="alert">{error}</p>}
    </form>
  );
}
