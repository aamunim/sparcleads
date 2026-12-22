import { handle } from './handler.ts';

Deno.serve((req) => handle(req, { env: Deno.env.toObject(), fetch }));
