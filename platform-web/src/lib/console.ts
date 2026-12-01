// Small rules of the platform console (spec §8.4), kept apart from the pages so they are tested.

export const STATUS_LABEL: Record<string, string> = {
  trial: 'Trial',
  active: 'Active',
  past_due: 'Past due',
  grace: 'Grace',
  read_only: 'Read-only',
  closing: 'Closing',
  pending_deletion: 'Pending deletion',
  deleted: 'Deleted',
  suspended: 'Suspended',
};

export function statusLabel(status: string): string {
  return STATUS_LABEL[status] ?? status;
}

export function canSuspend(status: string): boolean {
  return !['suspended', 'pending_deletion', 'deleted'].includes(status);
}

/** A short name for /i/<slug>/… from the institution's name: "Green School, Dhaka" → "green-school-dhaka". */
export function slugFromName(name: string): string {
  return name
    .toLowerCase()
    .normalize('NFKD')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 40)
    .replace(/-+$/g, '');
}

export function inviteUrl(origin: string, path: string): string {
  return new URL(path, origin).toString();
}
