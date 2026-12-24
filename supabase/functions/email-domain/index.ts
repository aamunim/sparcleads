import { handle } from './handler.ts';

Deno.serve((req) =>
  handle(req, {
    env: Deno.env.toObject(),
    fetch,
    // deno-lint-ignore no-explicit-any
    defer: (work) => (globalThis as any).EdgeRuntime?.waitUntil(work),
  })
);
