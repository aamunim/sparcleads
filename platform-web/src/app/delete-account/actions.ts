'use server';

import {
  deleteWithPassword,
  sendRequest,
  type DeleteOutcome,
  type RequestInput,
  type RequestOutcome,
  type SignInInput,
} from '@/lib/accountDeletion';

// Server side, so the password and the session token are never handled by page scripts beyond the form.
export async function deleteNow(input: SignInInput): Promise<DeleteOutcome> {
  return deleteWithPassword(input);
}

export async function askDeletion(input: RequestInput): Promise<RequestOutcome> {
  return sendRequest(input);
}
