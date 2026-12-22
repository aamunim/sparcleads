import type { Metadata } from 'next';
import DeleteForm from './DeleteForm';

export const metadata: Metadata = { title: 'Delete your account · Admission Tracker', robots: { index: true, follow: false } };

// Linked from the Play listing's Data safety form (§1.10): works without the app and without signing in.
export default function DeleteAccountPage() {
  return (
    <main>
      <h1>অ্যাকাউন্ট মুছে ফেলুন</h1>
      <p lang="en">Delete your Admission Tracker account</p>

      <p>
        <strong>যা মুছে যায়:</strong> নাম, ইমেইল, ফোন ও ছবি; সাইন-ইন; নোটিফিকেশন, ফোন আর অ্যাপ সেশন; নিজের সেভ করা
        ফিল্টার ও তারকা।
        <br />
        <span lang="en">Deleted: your name, email, phone and photo; the login; notifications, phones and sessions; your saved filters and stars.</span>
      </p>
      <p>
        <strong>যা থেকে যায়:</strong> লিড, কল, নোট, পেমেন্ট ও ইতিহাস প্রতিষ্ঠানের কাছে “Deleted user” নামে থাকে। আপনার
        লিডগুলো কারো নামে থাকে না।
        <br />
        <span lang="en">Kept: leads, calls, notes, payments and history stay with the institution as “Deleted user”; your leads become unassigned.</span>
      </p>

      <DeleteForm />

      <p className="muted">
        <a href="/privacy">গোপনীয়তা নীতি · Privacy policy</a>
      </p>
    </main>
  );
}
