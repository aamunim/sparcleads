import { handle } from './handler.ts';

declare const EdgeRuntime: { waitUntil: (p: Promise<unknown>) => void } | undefined;

Deno.serve((req) =>
  handle(req, {
    env: Deno.env.toObject(),
    fetch,
    defer: (p) => {
      if (typeof EdgeRuntime !== 'undefined') EdgeRuntime.waitUntil(p);
    },
  })
);
