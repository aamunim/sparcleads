'use server';

import { headers } from 'next/headers';
import { submitOptout, type StopAnswer } from '@/lib/optout';

export async function stopMessages(token: string, all: boolean): Promise<StopAnswer> {
  return submitOptout(token, all, (await headers()).get('user-agent'));
}
